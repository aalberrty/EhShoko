#!/bin/sh
# The app's build number: the number of the pull request a build comes from.
#
# Every merge into the integration branches has the subject "<title> (#<n>)", so the number is
# taken from the newest commit on the first-parent history of the commit being built whose
# subject ends in "(#<n>)". A branch that is not merged yet therefore carries the number of the
# last pull request merged into the branch it was cut from. Without such a commit (a shallow
# checkout, a copy without .git, no git) the number is 0.
#
#   build_number.sh [<repository>]                  prints the number
#   build_number.sh --header <file> [<repository>]  writes "#define EHSHOKO_BUILD_NUMBER <n>"
#                                                    to <file>, only when it changes
#
# The Xcode target "BuildNumber" runs the second form on every build; the app's and the share
# extension's Info.plist are preprocessed with that header, so both always carry one number.
set -u

fallback=0

number() {
    found=$(git -C "$1" log --first-parent --format=%s HEAD 2>/dev/null \
        | sed -n -E '/\(#[0-9]+\)$/{s/.*\(#([0-9]+)\)$/\1/p;q;}')
    echo "${found:-$fallback}"
}

if [ "${1:-}" = "--header" ]; then
    [ $# -ge 2 ] || { echo "usage: $0 --header <file> [<repository>]" >&2; exit 64; }
    file=$2
    line="#define EHSHOKO_BUILD_NUMBER $(number "${3:-.}")"
    # Rewriting an unchanged header would reprocess both Info.plists on every build.
    if [ "$(cat "$file" 2>/dev/null)" != "$line" ]; then
        mkdir -p "$(dirname "$file")"
        echo "$line" > "$file"
    fi
else
    number "${1:-.}"
fi
