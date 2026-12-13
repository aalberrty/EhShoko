#!/usr/bin/env python3
"""Fails when a built app links strongly to a system library its oldest iOS may not have.

  python3 -I Scripts/check_os_links.py <path to EhShoko.app> [--runtime-root <RuntimeRoot>]...

A strong link to a missing library stops the app in dyld before any of its code runs, so a
build that succeeds says nothing about it. Checks every Mach-O file in the bundle (the app,
`EhShoko.debug.dylib` in a Debug build, frameworks, extensions):

  - against the SDK: a library whose .tbd now names another install name was folded into
    that one, and the binary still refers to it by its old name (`$ld$previous`, chosen
    because the minimum is older than the move). Older systems have the old library, newer
    ones may not (iOS 18.4 dropped `/usr/lib/swift/libswiftWebKit.dylib` for WebKit.framework).
  - against every installed iOS simulator runtime as old as the minimum's major version (or
    the roots given): each strongly linked system library must be there.

Weak links (`LC_LOAD_WEAK_DYLIB`) are allowed: dyld skips them when they are absent.
Exit status 1 names each offending link; 0 when there is none. Needs Xcode (`xcrun`).
"""
import argparse
import json
import os
import re
import subprocess
import sys
from pathlib import Path

MACHO_MAGICS = {
    b"\xfe\xed\xfa\xce", b"\xce\xfa\xed\xfe", b"\xfe\xed\xfa\xcf", b"\xcf\xfa\xed\xfe",
    b"\xca\xfe\xba\xbe", b"\xbe\xba\xfe\xca",
}
SYSTEM_PREFIXES = ("/usr/lib/", "/System/Library/")


def run(*arguments):
    return subprocess.run(arguments, check=True, capture_output=True, text=True).stdout


def macho_files(app):
    for path in sorted(Path(app).rglob("*")):
        if path.is_file() and not path.is_symlink():
            with path.open("rb") as handle:
                if handle.read(4) in MACHO_MAGICS:
                    yield path


def strong_system_links(binary):
    """The system libraries `binary` loads without `weak`, from `otool -L`."""
    links = set()
    for line in run("xcrun", "otool", "-L", str(binary)).splitlines()[1:]:
        match = re.match(r"\s+(\S.*?) \((.*)\)$", line)
        if not match:
            continue
        path, details = match.groups()
        if path.startswith(SYSTEM_PREFIXES) and "weak" not in details.split(", "):
            links.add(path)
    return links


def minimum_version(binary):
    """The `minos` of the binary's LC_BUILD_VERSION, e.g. "18.0"."""
    for line in run("xcrun", "otool", "-l", str(binary)).splitlines():
        match = re.match(r"\s+minos (\d+\.\d+)", line)
        if match:
            return match.group(1)
    return None


def tbd_path(sdk, library):
    stub = Path(sdk + library)
    if ".framework/" in library:
        return stub.with_name(stub.name + ".tbd")
    return stub.with_suffix(".tbd")


def renamed_in_sdk(sdk, library):
    """The library's install name in the SDK when it differs from `library`, else None."""
    tbd = tbd_path(sdk, library)
    if not tbd.exists():
        return None
    match = re.search(r"^install-name:\s*'?([^'\n]+)'?", tbd.read_text(errors="replace"), re.M)
    if match and match.group(1).strip() != library:
        return match.group(1).strip()
    return None


def runtime_roots(minimum):
    """Installed iOS simulator runtimes of the minimum's major version, oldest first."""
    if not minimum:
        return []
    major = minimum.split(".")[0]
    listing = json.loads(run("xcrun", "simctl", "list", "runtimes", "-j"))
    roots = []
    for runtime in listing.get("runtimes", []):
        if runtime.get("platform", "iOS") != "iOS" or not runtime.get("isAvailable", True):
            continue
        if runtime.get("version", "").split(".")[0] == major and runtime.get("runtimeRoot"):
            roots.append((runtime["version"], runtime["runtimeRoot"]))
    return sorted(roots, key=lambda item: [int(part) for part in item[0].split(".")])


def present_in(root, library):
    target = Path(root + library)
    if target.exists():
        return True
    # Frameworks are found by their folder; the binary may live only in the dyld cache.
    framework = re.match(r"(.*?\.framework)/", library)
    return bool(framework and Path(root + framework.group(1)).is_dir())


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("app")
    parser.add_argument("--runtime-root", action="append", default=[],
                        help="a simulator RuntimeRoot to check instead of the installed ones")
    options = parser.parse_args()

    sdk = run("xcrun", "--sdk", "iphonesimulator", "--show-sdk-path").strip()
    binaries = list(macho_files(options.app))
    if not binaries:
        print(f"check_os_links: no Mach-O files in {options.app}", file=sys.stderr)
        return 1
    links = {binary: strong_system_links(binary) for binary in binaries}
    minimum = min((v for v in map(minimum_version, binaries) if v),
                  key=lambda v: [int(p) for p in v.split(".")], default=None)
    if options.runtime_root:
        roots = [(Path(root).name, root) for root in options.runtime_root]
    else:
        roots = runtime_roots(minimum)

    problems = []
    for binary, libraries in links.items():
        name = os.path.relpath(binary, options.app)
        for library in sorted(libraries):
            renamed = renamed_in_sdk(sdk, library)
            if renamed:
                problems.append(f"{name}: links {library}, which the SDK has folded into "
                                f"{renamed}; newer systems may lack it")
            for version, root in roots:
                if not present_in(root, library):
                    problems.append(f"{name}: links {library}, which iOS {version} lacks")

    checked = ", ".join(f"iOS {version}" for version, _ in roots) or "no runtime installed"
    print(f"check_os_links: {len(binaries)} binaries, minimum iOS {minimum}, "
          f"against the SDK and {checked}")
    for problem in problems:
        print(f"error: {problem}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
