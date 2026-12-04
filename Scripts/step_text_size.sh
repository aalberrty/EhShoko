#!/usr/bin/env bash
# Steps a booted simulator's text size up to the largest and back, as a person does in
# Settings (slowly) or by dragging Control Centre's slider (quickly), and puts it back to Large.
# With a `tabbar-*-hold` walk running (UITests/Walks/TabBarWalks.swift), it is the way to see
# whether the floating tab bar lays itself out without end on an iPad from iOS 26.
#
#   step_text_size.sh <udid> [seconds between sizes] [passes]
#
# Defaults: 0.3 s between sizes (a drag), five passes. 6 s is about what a person takes in
# Settings › Accessibility. Each pass waits 8 s at the end.
set -euo pipefail

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
udid="${1:?usage: step_text_size.sh <udid> [seconds between sizes] [passes]}"
gap="${2:-0.3}"
passes="${3:-5}"

sizes=(large extra-large extra-extra-large extra-extra-extra-large
  accessibility-medium accessibility-large accessibility-extra-large
  accessibility-extra-extra-large accessibility-extra-extra-extra-large
  accessibility-extra-extra-large accessibility-extra-large accessibility-large
  accessibility-medium extra-extra-extra-large extra-extra-large extra-large)

trap 'xcrun simctl ui "$udid" content_size large' EXIT
for ((pass = 1; pass <= passes; pass++)); do
  for size in "${sizes[@]}"; do
    xcrun simctl ui "$udid" content_size "$size"
    sleep "$gap"
  done
  echo "$(date +%H:%M:%S) pass $pass"
  sleep 8
done
