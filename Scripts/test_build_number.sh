#!/bin/sh
# Checks the rule in build_number.sh on small repositories made for the purpose.
set -eu
script="$(cd "$(dirname "$0")" && pwd)/build_number.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failures=0

expect() {
    got=$("$script" "$2")
    if [ "$got" = "$3" ]; then echo "ok   $1: $got"; else echo "FAIL $1: $got, expected $3"; failures=$((failures + 1)); fi
}
commit() { git -C "$repo" commit -q --allow-empty -m "$1"; }

repo="$work/repo"
git init -q -b main "$repo"
git -C "$repo" config user.name test
git -C "$repo" config user.email test@example.invalid

commit "first commit"
expect "no pull request yet" "$repo" 0
commit "feat: something (I1) (#12)"
expect "squash-merged pull request" "$repo" 12
commit "a commit straight on the branch"
expect "later commits keep the number" "$repo" 12
commit "fix: mentions (#99) in the middle"
expect "a number inside the subject does not count" "$repo" 12

git -C "$repo" checkout -q -b task
commit "work in progress (#40)"
commit "more work"
git -C "$repo" checkout -q main
commit "chore: another (#13)"
git -C "$repo" merge -q --no-ff -m "chore: merge the task (#14)" task
expect "merge commit" "$repo" 14
git -C "$repo" checkout -q task
expect "unmerged branch: its own history" "$repo" 40
commit "fix: later work on the task (#41)"
git -C "$repo" checkout -q main
git -C "$repo" merge -q --no-ff -m "Merge branch task into main" task
expect "second parents are not followed" "$repo" 14

git clone -q --depth 1 "file://$repo" "$work/shallow"
expect "shallow checkout of an unnumbered merge" "$work/shallow" 0
mkdir "$work/plain"
expect "no git history" "$work/plain" 0

header="$work/out/BuildNumber.h"
"$script" --header "$header" "$repo"
expect_line="#define EHSHOKO_BUILD_NUMBER 14"
[ "$(cat "$header")" = "$expect_line" ] && echo "ok   header written" || { echo "FAIL header: $(cat "$header")"; failures=$((failures + 1)); }
touch -t 200001010000 "$header"
"$script" --header "$header" "$repo"
[ -z "$(find "$header" -newermt 2001-01-01)" ] && echo "ok   unchanged header left alone" || { echo "FAIL unchanged header rewritten"; failures=$((failures + 1)); }

[ "$failures" -eq 0 ] || { echo "$failures failed"; exit 1; }
