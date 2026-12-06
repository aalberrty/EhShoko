#!/usr/bin/env python3
"""Makes the recipe by which the app builds a Core ML package from its author's own file, and
proves that the recipe gives the package's bytes.

A model the project may not pass on can still be built on the device: the app downloads the
author's weights (a safetensors file) and writes the package from them. What it needs for
that holds no trained number:

  recipe.json              for each block of the package's weight file, the rule by which it
                           follows from the author's tensors (names, sizes, positions)
  model.mlmodel.template   the package's description with the few trained numbers it holds
                           set to zero; the recipe says where they go
  Manifest.json            the package's list of files, unchanged
  NOTICE.md                whose software the description translates, and what was changed

These files are made here, once, from a package we converted and the author's file. They
are not kept in the repository: they go to the public model store.

  python3 Scripts/translation_recipe.py make --artifact det-k2xl-768 \\
      --source model.safetensors --source-address https://… --package K2XL-r768-fp16.mlpackage \\
      --licence LICENSE --out recipe/
  python3 Scripts/translation_recipe.py build --source model.safetensors --recipe recipe/ --out built/
  python3 Scripts/translation_recipe.py vectors

`make` explains every block (a block it cannot explain stops it), writes the files, builds
the package again from them alone and compares it byte for byte with the one given. It also
builds from tensors of zeros, to show what the recipe itself contributes. `build` is the
reference for the app's `ModelBuilder`: the same rules in the same order of operations.
`vectors` prints the numbers the package's tests hold the Swift rules to, from made-up
tensors.

Every rule is single IEEE operations in a stated order and type, so its result does not
depend on the machine: no library `exp` or `pow`, no linear-algebra routine, no fused
multiply-add. Needs NumPy and nothing else.
"""
import argparse
import hashlib
import json
import math
import struct
import sys
from pathlib import Path

import numpy as np

f32, f64 = np.float32, np.float64
FORMAT = 1
PACKAGE_FILES = ("Manifest.json", "Data/com.apple.CoreML/model.mlmodel", "Data/com.apple.CoreML/weights/weight.bin")
# A description may hold small trained tensors written in place. Up to this many values a
# tensor is looked for there.
INLINE_LIMIT = 64
# Corrections are for the rounding noise of the converter's own arithmetic, never a way to
# carry numbers: only this rule may have them, and only this share of a block.
CORRECTED_RULES = ("value_projection",)
CORRECTION_SHARE = 0.005


# --- The two file formats -------------------------------------------------------------------

def read_safetensors(path):
    """→ {name: array}. 8 bytes of length, that many bytes of JSON (name → dtype, shape,
    data_offsets counted from the end of the JSON), then the little-endian arrays."""
    with open(path, "rb") as file:
        (length,) = struct.unpack("<Q", file.read(8))
        table = json.loads(file.read(length))
    table.pop("__metadata__", None)
    data = np.memmap(path, mode="r", offset=8 + length)
    tensors = {}
    for name, entry in table.items():
        if entry["dtype"] != "F32":
            continue
        count = int(np.prod(entry["shape"], dtype=np.int64))
        tensors[name] = np.frombuffer(data, dtype="<f4", count=count, offset=entry["data_offsets"][0]).reshape(entry["shape"])
    return tensors


def read_weight_file(path):
    """→ [flat array of 16-bit patterns] in the file's order. A 64-byte header (count,
    version 2), then for each block a 64-byte record (marker, type, bytes, where the data
    starts, unused bits) and its data, every record on a 64-byte boundary."""
    data = np.memmap(path, mode="r")
    count, version = struct.unpack_from("<II", data, 0)
    assert version == 2, f"weight file version {version}"
    blocks, position = [], 64
    for _ in range(count):
        marker, kind, size, offset, _ = struct.unpack_from("<IIQQQ", data, position)
        assert marker == 0xDEADBEEF and offset == position + 64, f"record at {position}"
        assert kind == 1, f"block at {position} is not 16-bit floats (type {kind})"
        blocks.append(np.frombuffer(data, dtype="<u2", count=size // 2, offset=offset))
        position = (offset + size + 63) // 64 * 64
    assert offset + size == len(data), "bytes after the last block"
    return blocks


def write_weight_file(path, blocks):
    with open(path, "wb") as file:
        file.write(struct.pack("<II", len(blocks), 2) + bytes(56))
        for block in blocks:
            file.write(bytes(-file.tell() % 64))
            file.write(struct.pack("<IIQQQ", 0xDEADBEEF, 1, block.nbytes, file.tell() + 64, 0) + bytes(32))
            file.write(block.tobytes())


# --- The rules ------------------------------------------------------------------------------

def half(values):
    """32-bit or 64-bit floats → 16-bit patterns, rounded once to nearest, ties to even."""
    with np.errstate(over="ignore"):
        return np.ascontiguousarray(values).astype("<f2").view("<u2").reshape(-1)


LN2_HIGH = float.fromhex("0x1.62e42fee00000p-1")
LN2_LOW = float.fromhex("0x1.a39ef35793c76p-33")
LN2_INVERSE = float.fromhex("0x1.71547652b82fep+0")
LN_10000 = float.fromhex("0x1.26bb1bbb55516p+3")
EXP_TERMS = 14
EXP_LIMIT = 40.0


def exact_exp(x):
    """e to the x in 64-bit floats by a fixed sequence of additions, multiplications and
    divisions, so every machine gives the same bits (a library's `exp` may differ in the last
    place). x = k ln 2 + r, the series of e to the r by Horner's rule, times 2 to the k.
    Within a few units in the last place of the true value, which is far more than a result
    rounded to 16 or 32 bits needs. Outside ±40 the result is that of ±40."""
    x = float(x)
    if x != x:
        return x
    x = min(max(x, -EXP_LIMIT), EXP_LIMIT)
    k = math.floor(x * LN2_INVERSE + 0.5)
    r = (x - k * LN2_HIGH) - k * LN2_LOW
    p = 1.0
    for n in range(EXP_TERMS, 0, -1):
        p = 1.0 + r * p / float(n)
    return math.ldexp(p, k)


def position_table(table, grid_in, grid_out):
    """A square table of positions resized as PyTorch's bicubic resize with antialiasing
    does it (a = -0.5): the width first, then the height, each output t = s0 w0, then
    t = t + sj wj from left to right, all in 32-bit floats. Row 0 is copied."""
    assert grid_in >= grid_out, "only pinned for a table that gets smaller"
    scale = f32(grid_in) / f32(grid_out)
    support = f32(2) * scale
    inverse = f32(f64(1) / f64(scale))
    taps = []
    for i in range(grid_out):
        centre = scale * f32(i + 0.5)
        first = max(int(centre - support + f32(0.5)), 0)
        count = min(int(centre + support + f32(0.5)), grid_in) - first
        weights = []
        for j in range(count):
            x = abs(f32(f32(f32(j + first) - centre + f32(0.5)) * inverse))
            a = f32(-0.5)
            if x < 1:
                w = ((a + f32(2)) * x - (a + f32(3))) * x * x + f32(1)
            elif x < 2:
                w = ((a * x - f32(5) * a) * x + f32(8) * a) * x - f32(4) * a
            else:
                w = f32(0)
            weights.append(f32(w))
        total = f32(0)
        for w in weights:
            total = f32(total + w)
        taps.append((first, [f32(w / total) for w in weights]))

    def along(x, axis):
        x = np.moveaxis(x, axis, 0)
        out = np.empty((grid_out,) + x.shape[1:], f32)
        for i, (first, weights) in enumerate(taps):
            t = x[first] * weights[0]
            for j in range(1, len(weights)):
                t = t + x[first + j] * weights[j]
            out[i] = t
        return np.moveaxis(out, 0, axis)

    width = table.shape[-1]
    grid = np.asarray(table[0, 1:], dtype=f32).reshape(grid_in, grid_in, width)
    grid = along(along(grid, 1), 0)
    return half(np.concatenate([np.asarray(table[0, :1], dtype=f32), grid.reshape(-1, width)], 0))


def proposals(grid):
    g = (np.arange(grid, dtype=f32) + f32(0.5)) / f32(grid)
    gy, gx = np.meshgrid(g, g, indexing="ij")
    xy = np.stack([gx, gy], -1).reshape(-1, 2)
    valid = ((xy > f32(0.01)) & (xy < f32(0.99))).all(-1, keepdims=True)
    return xy, valid


def sine_divisors(count):
    """1 / 10000^(2 floor(i / 2) / count) for the sine position code: the exponent in 32-bit
    floats, the power as `exact_exp` of the exponent times ln 10000 rounded once to 32 bits,
    the division in 32-bit floats."""
    out = np.empty(count, f32)
    for i in range(count):
        exponent = f32(2) * f32(i // 2) / f32(count)
        power = f32(exact_exp(float(exponent) * LN_10000))
        out[i] = f32(1) / power
    return half(out)


def value_projection(queries, weight, bias, heads):
    """queries · weightᵀ + bias, which the converter worked out ahead of time: for each
    output the sum over the input index in rising order in 64-bit floats, then the bias,
    rounded once to 16 bits; laid out as (heads, queries, width / heads)."""
    q = np.asarray(queries, dtype=f64)
    w = np.asarray(weight, dtype=f64)
    acc = np.zeros((q.shape[0], w.shape[0]), f64)
    for k in range(q.shape[1]):
        acc += q[:, k:k + 1] * w[None, :, k]
    acc += np.asarray(bias, dtype=f64)
    with np.errstate(over="ignore"):
        halves = acc.astype("<f2")
    return half(halves.reshape(q.shape[0], heads, -1).transpose(1, 0, 2))


def rule_values(entry, tensors):
    """What a rule gives, as 16-bit patterns, before any correction."""
    rule = entry["op"]
    if rule == "cast":
        out = half(tensors[entry["source"]])
    elif rule == "part":
        flat = tensors[entry["source"]].reshape(-1)
        assert flat.size % entry["of"] == 0
        n = flat.size // entry["of"]
        out = half(flat[entry["part"] * n:(entry["part"] + 1) * n])
    elif rule == "columns":
        out = half(tensors[entry["source"]][:entry["rows"], entry["first"]:entry["first"] + entry["count"]])
    elif rule == "exp_columns":
        cut = tensors[entry["source"]][:entry["rows"], entry["first"]:entry["first"] + entry["count"]]
        out = half(np.array([exact_exp(v) for v in cut.reshape(-1)], f64))
    elif rule == "position_table":
        out = position_table(tensors[entry["source"]], entry["grid_in"], entry["grid_out"])
    elif rule == "proposal_centres":
        xy, valid = proposals(entry["grid"])
        out = half(np.where(valid, xy, f32(0)))
    elif rule == "proposal_sizes":
        xy, valid = proposals(entry["grid"])
        out = half(np.where(valid, np.full_like(xy, 0.05), f32(0)))
    elif rule == "sine_divisors":
        out = sine_divisors(entry["count"])
    elif rule == "value_projection":
        rows = tensors[entry["weight"]].shape[0] // entry["of"]
        cut = slice(entry["part"] * rows, (entry["part"] + 1) * rows)
        out = value_projection(tensors[entry["queries"]][:entry["rows"]], tensors[entry["weight"]][cut],
                               tensors[entry["bias"]][cut], entry["heads"])
    else:
        raise ValueError(f"unknown rule {rule}")
    return out


def make_block(entry, tensors):
    """One block of the weight file as 16-bit patterns."""
    out = rule_values(entry, tensors)
    if entry.get("corrections"):
        # Steps of the 16-bit pattern as a number: +1 is the next value away from zero.
        out = out.copy()
        for index, steps in entry["corrections"]:
            out[index] = (int(out[index]) + steps) & 0xFFFF
    assert "n" not in entry or out.size == entry["n"], (entry, out.size)
    return out


# --- Building: the reference for the app's ModelBuilder -------------------------------------

def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as file:
        for chunk in iter(lambda: file.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def build(tensors, recipe, recipe_folder, package):
    """Writes the package from the tensors and the recipe's files."""
    weights = package / PACKAGE_FILES[2]
    weights.parent.mkdir(parents=True, exist_ok=True)
    write_weight_file(weights, [make_block(entry, tensors) for entry in recipe["blobs"]])
    description = bytearray((recipe_folder / "model.mlmodel.template").read_bytes())
    for entry in recipe["inline"]:
        values = half(tensors[entry["source"]]).tobytes()
        assert len(values) == 2 * entry["n"], entry
        end = entry["at"] + len(values)
        assert description[entry["at"]:end] == bytes(len(values)), "the template is not empty there"
        description[entry["at"]:end] = values
    (package / PACKAGE_FILES[1]).write_bytes(description)
    (package / PACKAGE_FILES[0]).write_bytes((recipe_folder / "Manifest.json").read_bytes())


def check_source(path, recipe):
    source = recipe["source"]
    if path.stat().st_size != source["bytes"] or sha256(path) != source["sha256"]:
        sys.exit(f"{path} is not the file the recipe was made for")


def command_build(arguments):
    recipe = json.loads((arguments.recipe / "recipe.json").read_text())
    check_source(arguments.source, recipe)
    package = arguments.out / recipe["package"]
    build(read_safetensors(arguments.source), recipe, arguments.recipe, package)
    for name in PACKAGE_FILES:
        print(f"{(package / name).stat().st_size:>12,}  {sha256(package / name)}  {name}")


# --- Making a recipe ------------------------------------------------------------------------

def explain(block, tensors, halves, by_bytes):
    """The rule that gives `block` (16-bit patterns), or None."""
    same = lambda values: values.size == block.size and np.array_equal(values, block)
    name = by_bytes.get(hashlib.sha1(block.tobytes()).digest())
    if name:
        return dict(op="cast", source=name)
    for name, values in halves.items():
        if values.size > block.size and values.size % block.size == 0:
            for part in range(values.size // block.size):
                if same(values[part * block.size:(part + 1) * block.size]):
                    return dict(op="part", source=name, part=part, of=values.size // block.size)
    for rule in ("columns", "exp_columns"):
        for name, tensor in tensors.items():
            if tensor.ndim != 2 or tensor.shape[1] > 16:
                continue
            for first in range(tensor.shape[1]):
                for count in range(1, tensor.shape[1] - first + 1):
                    rows = block.size // count
                    entry = dict(op=rule, source=name, rows=rows, first=first, count=count)
                    if rows * count == block.size and 0 < rows <= tensor.shape[0] and same(rule_values(entry, tensors)):
                        return entry
    grid = math.isqrt(block.size // 2)
    if 2 * grid * grid == block.size:
        for rule in ("proposal_centres", "proposal_sizes"):
            entry = dict(op=rule, grid=grid)
            if same(rule_values(entry, tensors)):
                return entry
    if block.size <= 4096 and same(sine_divisors(block.size)):
        return dict(op="sine_divisors", count=block.size)
    for name, tensor in tensors.items():
        if tensor.ndim != 3 or tensor.shape[0] != 1 or block.size % tensor.shape[2]:
            continue
        grid_in, grid_out = math.isqrt(tensor.shape[1] - 1), math.isqrt(block.size // tensor.shape[2] - 1)
        if grid_in ** 2 + 1 == tensor.shape[1] and (grid_out ** 2 + 1) * tensor.shape[2] == block.size and grid_out <= grid_in:
            entry = dict(op="position_table", source=name, grid_in=grid_in, grid_out=grid_out)
            if same(rule_values(entry, tensors)):
                return entry
    return explain_value_projection(block, tensors)


def explain_value_projection(block, tensors):
    """A packed attention weight applied to the first rows of a table of queries. A candidate
    is tried on its first row with ordinary arithmetic before the exact sum is made."""
    def decode(patterns):
        return patterns.view("<f2").astype(f64)

    for weight_name, weight in tensors.items():
        bias_name = weight_name.replace("in_proj_weight", "in_proj_bias")
        if not weight_name.endswith("in_proj_weight") or weight.ndim != 2 or bias_name not in tensors:
            continue
        width = weight.shape[0] // 3
        if weight.shape[0] != 3 * width or block.size % width:
            continue
        rows = block.size // width
        for queries_name, queries in tensors.items():
            if queries.ndim != 2 or queries.shape[1] != weight.shape[1] or queries.shape[0] < rows:
                continue
            for part in range(3):
                cut = slice(part * width, (part + 1) * width)
                first = queries[0].astype(f64) @ weight[cut].astype(f64).T + tensors[bias_name][cut].astype(f64)
                for heads in (1, 2, 4, 8, 16, 32):
                    if width % heads:
                        continue
                    seen = decode(block).reshape(heads, rows, -1)[:, 0, :].reshape(-1)
                    if not np.allclose(seen, first, rtol=1e-2, atol=1e-3):
                        continue
                    entry = dict(op="value_projection", queries=queries_name, rows=rows, weight=weight_name,
                                 bias=bias_name, part=part, of=3, heads=heads)
                    got = rule_values(entry, tensors)
                    wrong = np.flatnonzero(got != block)
                    if wrong.size <= CORRECTION_SHARE * block.size:
                        steps = block.astype(np.int64)[wrong] - got.astype(np.int64)[wrong]
                        if wrong.size:
                            entry["corrections"] = [[int(i), int(s)] for i, s in zip(wrong, steps)]
                        return entry
    return None


def find_inline(description, tensors):
    """Where the description itself holds a small trained tensor, as 16-bit floats. A tensor
    of two values or more is found wherever its bytes are. One value is two bytes, which
    may be anything, so it is taken only when it occurs exactly once."""
    found, skipped = [], []
    for name, tensor in tensors.items():
        if tensor.size > INLINE_LIMIT:
            continue
        values = half(tensor).tobytes()
        if not any(values):
            continue
        places, at = [], description.find(values)
        while at >= 0:
            places.append(at)
            at = description.find(values, at + 1)
        if tensor.size == 1 and len(places) > 1:
            skipped.append((name, len(places)))
            continue
        found += [dict(at=at, source=name, n=int(tensor.size)) for at in places]
    found.sort(key=lambda entry: entry["at"])
    for before, after in zip(found, found[1:]):
        assert before["at"] + 2 * before["n"] <= after["at"], f"two tensors at one place: {before}, {after}"
    return found, skipped


RF_DETR_NOTICE = """# {artifact}: what the app needs to build this model on the device

These files hold no trained number. With them the app writes the Core ML package
`{package}`
from the weights its author publishes, which each device downloads from the author:

- `recipe.json`: for each block of the package's weight file, how it follows from the
  author's tensors (names, sizes, positions, and {corrections} corrections of the last place for
  the converter's own rounding).
- `model.mlmodel.template`: the network as Core ML operations, with the {inline} trained numbers
  it held set to zero. The recipe says where they go.
- `Manifest.json`: the package's list of files.

The author's file: `{file}`, {bytes:,} bytes, SHA-256
`{sha256}`{address}.

## Whose work this is

`model.mlmodel.template` is a translation of the RF-DETR software (version 1.5.2) into Core
ML operations.

RF-DETR. Copyright 2025 Roboflow, Inc. Licensed under the Apache License, Version 2.0; the
licence's full text is in `LICENSE` beside this file. https://github.com/roboflow/rf-detr

The source files of RF-DETR that describe the network say they are copied or modified from
other work, and carry these lines:

- LW-DETR (https://github.com/Atten4Vis/LW-DETR). Copyright (c) 2024 Baidu.
- Conditional DETR (https://github.com/Atten4Vis/ConditionalDETR). Copyright (c) 2021 Microsoft.
- Deformable DETR (https://github.com/fundamentalvision/Deformable-DETR). Copyright (c) 2020
  SenseTime.
- DETR (https://github.com/facebookresearch/detr). Copyright (c) Facebook, Inc. and its
  affiliates.
- Hugging Face's DINOv2 (https://github.com/huggingface/transformers). Copyright 2024 Meta
  Inc. and the HuggingFace Inc. team.

## What was changed

The network was traced at 768 x 768 pixels for one image at a time and converted to a Core
ML program with 16-bit floats (coremltools 8.3.0). For the conversion the deformable
attention was rewritten to use at most five axes, and the position table was resized for
768 pixels ahead of time. Then every trained number was removed from the description.

The weights are not part of these files and not covered by this notice. Their author
states their terms on the model's own page.
"""

# The notice that goes with a recipe names the software its description translates, so it is
# written for each artifact.
NOTICES = {"det-k2xl-768": RF_DETR_NOTICE}


def command_make(arguments):
    if arguments.artifact not in NOTICES:
        sys.exit(f"No notice is written for {arguments.artifact}: add one to NOTICES first.")
    tensors = read_safetensors(arguments.source)
    package = arguments.package
    blocks = read_weight_file(package / PACKAGE_FILES[2])
    with np.errstate(over="ignore"):
        halves = {name: half(tensor) for name, tensor in tensors.items()}
    by_bytes = {}
    for name, values in halves.items():
        by_bytes.setdefault(hashlib.sha1(values.tobytes()).digest(), name)

    entries, unexplained = [], []
    for index, block in enumerate(blocks):
        entry = explain(block, tensors, halves, by_bytes)
        if entry is None:
            unexplained.append(f"block {index}: {block.size} values")
            continue
        corrections = entry.get("corrections", [])
        if corrections and entry["op"] not in CORRECTED_RULES:
            unexplained.append(f"block {index}: rule {entry['op']} would need {len(corrections)} corrections")
        entries.append(dict(n=int(block.size), **entry))
    if unexplained:
        sys.exit("The recipe cannot be made. Not explained:\n  " + "\n  ".join(unexplained))

    description = bytearray((package / PACKAGE_FILES[1]).read_bytes())
    inline, skipped = find_inline(bytes(description), tensors)
    for entry in inline:
        description[entry["at"]:entry["at"] + 2 * entry["n"]] = bytes(2 * entry["n"])

    recipe = dict(
        format=FORMAT, artifact=arguments.artifact, package=package.name,
        source=dict(file=arguments.source.name, bytes=arguments.source.stat().st_size, sha256=sha256(arguments.source)),
        inline=inline, blobs=entries,
    )
    out = arguments.out
    out.mkdir(parents=True, exist_ok=True)
    (out / "recipe.json").write_text(json.dumps(recipe, separators=(",", ":")))
    (out / "model.mlmodel.template").write_bytes(description)
    (out / "Manifest.json").write_bytes((package / PACKAGE_FILES[0]).read_bytes())
    corrections = sum(len(entry.get("corrections", [])) for entry in entries)
    (out / "NOTICE.md").write_text(NOTICES[arguments.artifact].format(
        artifact=arguments.artifact, package=package.name, corrections=corrections,
        inline=sum(entry["n"] for entry in inline),
        address=f", at\n{arguments.source_address}" if arguments.source_address else "", **recipe["source"]))
    if arguments.licence:
        (out / "LICENSE").write_bytes(arguments.licence.read_bytes())

    report(recipe, tensors, skipped)
    prove(recipe, tensors, out, package)
    weightless(recipe, tensors, out)
    for name in ("recipe.json", "model.mlmodel.template", "Manifest.json"):
        print(f"{(out / name).stat().st_size:>12,}  {sha256(out / name)}  {name}")


def report(recipe, tensors, skipped):
    rules = {}
    for entry in recipe["blobs"]:
        blocks, values = rules.get(entry["op"], (0, 0))
        rules[entry["op"]] = (blocks + 1, values + entry["n"])
    print(f"{len(recipe['blobs'])} blocks, {sum(entry['n'] for entry in recipe['blobs']):,} values")
    for rule, (blocks, values) in rules.items():
        print(f"  {rule:<18}{blocks:>4} blocks {values:>12,} values")
    for entry in recipe["blobs"]:
        if entry.get("corrections"):
            steps = sorted({steps for _, steps in entry["corrections"]})
            print(f"  {entry['op']}: {len(entry['corrections'])} of {entry['n']:,} values corrected, by steps {steps}")
    used = {entry[key] for entry in recipe["blobs"] for key in ("source", "queries", "weight", "bias") if key in entry}
    used |= {entry["source"] for entry in recipe["inline"]}
    print(f"author tensors read: {len(used)} of {len(tensors)}")
    print(f"trained numbers in the description: {sum(entry['n'] for entry in recipe['inline'])} at {len(recipe['inline'])} places")
    for entry in recipe["inline"]:
        print(f"  at {entry['at']}: {entry['source']} ({entry['n']})")
    for name, places in skipped:
        print(f"  not removed: the one value of {name} occurs {places} times (two bytes, which may be anything)")


def prove(recipe, tensors, recipe_folder, package):
    """Builds the package again from the recipe's files alone and compares it with ours."""
    import tempfile
    with tempfile.TemporaryDirectory() as folder:
        built = Path(folder) / package.name
        build(tensors, recipe, recipe_folder, built)
        for name in PACKAGE_FILES:
            if (built / name).read_bytes() != (package / name).read_bytes():
                sys.exit(f"PROOF FAILED: {name} built from the recipe is not the package's")
            print(f"same {(built / name).stat().st_size:>12,}  {sha256(built / name)}  {name}")
    print("PROVEN: the recipe gives the package byte for byte")


def weightless(recipe, tensors, recipe_folder):
    """What the recipe gives when the author's tensors are all zero: what it holds itself."""
    zeros = {name: np.zeros(tensor.shape, "<f4") for name, tensor in tensors.items()}
    left, total = {}, 0
    for entry in recipe["blobs"]:
        block = make_block(entry, zeros)
        total += block.size
        nonzero = int(np.count_nonzero(block))
        if nonzero:
            left[entry["op"]] = left.get(entry["op"], 0) + nonzero
    template = (recipe_folder / "model.mlmodel.template").read_bytes()
    empty = all(not any(template[entry["at"]:entry["at"] + 2 * entry["n"]]) for entry in recipe["inline"])
    print(f"from tensors of zeros: {total:,} values, not zero by rule: {left}")
    print("  (proposal_centres, proposal_sizes, sine_divisors: tables of the description; exp_columns: e^0 = 1;"
          " value_projection: its corrections)")
    print(f"the template is zero at every place the recipe fills: {empty}")


# --- The numbers the Swift tests hold the rules to ------------------------------------------

def made_up(seed, *shape):
    """Made-up numbers between -2 and 2, the same as the tests' `MadeUpTensors`."""
    state, values = seed, []
    for _ in range(int(np.prod(shape))):
        state = (state * 1103515245 + 12345) & 0x7FFFFFFF
        values.append(f32((state >> 8) % 4001 - 2000) / f32(1000))
    return np.array(values, f32).reshape(shape)


def vector_tensors():
    return {
        "table": made_up(1, 6, 4),
        "positions": made_up(2, 1, 1 + 6 * 6, 3),
        "queries": made_up(3, 5, 6),
        "attention.in_proj_weight": made_up(4, 12, 6),
        "attention.in_proj_bias": made_up(5, 12),
        "small": made_up(6, 3),
        "grid": made_up(7, 1, 1 + 96 * 96, 2),
        "long": made_up(8, 300000),
    }


PROJECTION = dict(op="value_projection", queries="queries", rows=4, weight="attention.in_proj_weight",
                  bias="attention.in_proj_bias", part=2, of=3, heads=2)
# Every rule once on small tensors, and one block with corrections: a whole recipe.
VECTOR_RULES = [
    dict(op="cast", source="table"),
    dict(op="part", source="table", part=1, of=3),
    dict(op="columns", source="table", rows=5, first=1, count=2),
    dict(op="exp_columns", source="table", rows=5, first=2, count=2),
    dict(op="position_table", source="positions", grid_in=6, grid_out=4),
    dict(op="proposal_centres", grid=5),
    dict(op="proposal_sizes", grid=5),
    dict(op="sine_divisors", count=10),
    PROJECTION,
    dict(PROJECTION, corrections=[[0, 1], [7, -2], [15, 3]]),
]
# Rules at the sizes of a real model, and blocks longer than one piece of the builder's work.
LARGER_RULES = [
    dict(op="position_table", source="grid", grid_in=96, grid_out=64),
    dict(op="proposal_centres", grid=64),
    dict(op="proposal_sizes", grid=64),
    dict(op="sine_divisors", count=128),
    dict(op="cast", source="long"),
    dict(op="part", source="long", part=1, of=3),
    dict(op="cast", source="long", corrections=[[0, 1], [262143, -1], [262144, 2], [299999, -3]]),
]
VECTOR_TEMPLATE = bytes(range(1, 5)) + bytes(6) + bytes(range(11, 25))
VECTOR_INLINE = [dict(at=4, source="small", n=3)]

FLOAT_EDGES = [0x00000000, 0x80000000, 0x3F800000, 0xBF800000, 0x3F801000, 0x3F801001, 0x3F803000, 0x3F802FFF,
               0x477FE000, 0x477FEFFF, 0x477FF000, 0x47800000, 0x7F7FFFFF, 0x7F800000, 0xFF800000, 0x7FC00000,
               0x7F800001, 0xFFC12345, 0x7F802000, 0x33000000, 0x33000001, 0x33800000, 0x33C00000, 0x33C00001,
               0x387FC000, 0x387FE000, 0x387FF000, 0x38800000, 0x38800800, 0x00000001, 0x007FFFFF, 0x32FFFFFF,
               0x3EAAAAAB, 0xC0490FDB, 0x3A83126F, 0x38FFFFFF]
DOUBLE_EDGES = [0x0000000000000000, 0x8000000000000000, 0x3FF0000000000000, 0x3FF0020000000000, 0x3FF0020000000001,
                0x3FF0060000000000, 0x3FF005FFFFFFFFFF, 0x40EFFC0000000000, 0x40EFFDFFFFFFFFFF, 0x40EFFE0000000000,
                0x40F0000000000000, 0x7FEFFFFFFFFFFFFF, 0x7FF0000000000000, 0xFFF0000000000000, 0x7FF8000000000000,
                0x7FF0000000000001, 0xFFF8123456789ABC, 0x3E60000000000000, 0x3E60000000000001, 0x3E70000000000000,
                0x3E78000000000000, 0x3E78000000000001, 0x3F0FF80000000000, 0x3F0FFC0000000000, 0x3F0FFE0000000000,
                0x3F10000000000000, 0x0000000000000001, 0x000FFFFFFFFFFFFF, 0x3E5FFFFFFFFFFFFF, 0x3FD5555555555555,
                0xC00921FB54442D18, 0x3F50624DD2F1A9FC,
                # A 64-bit number that rounds to 32 bits first would then round the wrong way.
                0x3FF0020000000001, 0x3FF001FFFFFFFFFF, 0x3FF0020000100000]
EXP_ARGUMENTS = [0.0, 1.0, -1.0, 0.5, -0.5, 0.34657359027997264, -0.34657359027997264, 0.3465735902799727, 1e-10,
                 -1e-10, 5.25, -17.5, 11.090354888959125, 11.1, 39.99, 40.0, 41.0, 1000.0, -40.0, -1000.0,
                 -1.0986122886681098, 2.302585092994046, -3.7, 0.0078125, float("inf"), float("-inf")]


def command_vectors(_):
    """Prints the Swift file the tests read their expected numbers from."""
    import tempfile
    tensors = vector_tensors()

    def numbers(values, width, per_line, indent=8):
        items = [f"0x{int(v):0{width}X}" for v in values]
        lines = [", ".join(items[i:i + per_line]) for i in range(0, len(items), per_line)]
        return ",\n".join(" " * indent + line for line in lines)

    def json_text(value):
        return json.dumps(value, separators=(",", ":"))

    with np.errstate(over="ignore", invalid="ignore"):
        float_halves = np.array(FLOAT_EDGES, "<u4").view("<f4").astype("<f2").view("<u2")
        double_halves = np.array(DOUBLE_EDGES, "<u8").view("<f8").astype("<f2").view("<u2")
    arguments = np.array(EXP_ARGUMENTS, "<f8").view("<u8")
    results = np.array([exact_exp(x) for x in EXP_ARGUMENTS], "<f8").view("<u8")
    blocks = [make_block(entry, tensors) for entry in VECTOR_RULES]
    blobs = [dict(n=int(block.size), **entry) for entry, block in zip(VECTOR_RULES, blocks)]
    with tempfile.TemporaryDirectory() as folder:
        write_weight_file(Path(folder) / "weight.bin", blocks)
        weights = (Path(folder) / "weight.bin").read_bytes()
    description = bytearray(VECTOR_TEMPLATE)
    for entry in VECTOR_INLINE:
        description[entry["at"]:entry["at"] + 2 * entry["n"]] = half(tensors[entry["source"]]).tobytes()

    out = print
    out("// Generated by `Scripts/translation_recipe.py vectors`. Do not edit: run the script again.")
    out("//")
    out("// What the script's rules, which are NumPy's arithmetic, give on made-up tensors")
    out("// (`MadeUpTensors`). The Swift rules are held to these numbers.\n")
    out("enum ModelRecipeVectors {")
    out("    /// 32-bit patterns, and the 16-bit pattern NumPy rounds each to.")
    out("    static let floatEdges: [UInt32] = [\n" + numbers(FLOAT_EDGES, 8, 8) + "\n    ]")
    out("    static let floatHalves: [UInt16] = [\n" + numbers(float_halves, 4, 12) + "\n    ]\n")
    out("    /// 64-bit patterns, and the 16-bit pattern NumPy rounds each to.")
    out("    static let doubleEdges: [UInt64] = [\n" + numbers(DOUBLE_EDGES, 16, 4) + "\n    ]")
    out("    static let doubleHalves: [UInt16] = [\n" + numbers(double_halves, 4, 12) + "\n    ]\n")
    out("    /// Arguments of the fixed-order `exp` and its results, as 64-bit patterns.")
    out("    static let expArguments: [UInt64] = [\n" + numbers(arguments, 16, 4) + "\n    ]")
    out("    static let expResults: [UInt64] = [\n" + numbers(results, 16, 4) + "\n    ]\n")
    out("    /// A recipe over the made-up tensors: every rule once, and one block with corrections.")
    out('    static let recipe = #"""')
    out('        {"format":%d,"artifact":"made-up","package":"MadeUp.mlpackage",' % FORMAT)
    out('        "source":{"file":"model.safetensors","bytes":0,"sha256":""},')
    out('        "inline":' + json_text(VECTOR_INLINE) + ",")
    out('        "blobs":[')
    out(",\n".join("        " + json_text(blob) for blob in blobs))
    out("        ]}")
    out('        """#\n')
    out("    /// The blocks of `recipe`, in its order.")
    out("    static let blocks: [[UInt16]] = [")
    out(",\n".join("        [\n" + numbers(block, 4, 12, 12) + "\n        ]" for block in blocks))
    out("    ]\n")
    out("    /// The weight file of `recipe`.")
    out(f"    static let weightFileSize = {len(weights)}")
    out(f'    static let weightFileSHA256 = "{hashlib.sha256(weights).hexdigest()}"\n')
    out("    /// A description with six empty bytes at 4, and what it is with `small` written there.")
    out("    static let template: [UInt8] = [\n" + numbers(VECTOR_TEMPLATE, 2, 12) + "\n    ]")
    out("    static let description: [UInt8] = [\n" + numbers(description, 2, 12) + "\n    ]\n")
    out("    /// Rules at a real model's sizes and blocks longer than one piece of the work: a block")
    out("    /// of a recipe, and the SHA-256 of its values as they are in the weight file.")
    out("    static let larger: [(blob: String, sha256: String)] = [")
    for entry in LARGER_RULES:
        block = make_block(entry, tensors)
        out('        (\n            #"' + json_text(dict(n=int(block.size), **entry)) + '"#,')
        out(f'            "{hashlib.sha256(block.tobytes()).hexdigest()}"\n        ),')
    out("    ]")
    out("}")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    make = commands.add_parser("make", help="make a recipe from a package and the author's file, and prove it")
    make.add_argument("--artifact", required=True, help="the artifact's name in the catalog")
    make.add_argument("--source", required=True, type=Path, help="the author's safetensors file")
    make.add_argument("--package", required=True, type=Path, help="our .mlpackage")
    make.add_argument("--out", required=True, type=Path, help="the folder the recipe's files are written to")
    make.add_argument("--source-address", help="where the author offers the file, for the notice")
    make.add_argument("--licence", type=Path, help="the full text of the licence the notice names, copied as LICENSE")
    make.set_defaults(run=command_make)
    builder = commands.add_parser("build", help="build the package from the author's file and a recipe")
    builder.add_argument("--source", required=True, type=Path)
    builder.add_argument("--recipe", required=True, type=Path, help="the folder `make` wrote")
    builder.add_argument("--out", required=True, type=Path)
    builder.set_defaults(run=command_build)
    vectors = commands.add_parser("vectors", help="print the numbers the Swift tests hold the rules to")
    vectors.set_defaults(run=command_vectors)
    arguments = parser.parse_args()
    arguments.run(arguments)


if __name__ == "__main__":
    main()
