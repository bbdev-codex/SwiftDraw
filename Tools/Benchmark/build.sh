#!/bin/bash
# Build the same client against separate, already checked-out SwiftDraw revisions on macOS.
set -euo pipefail
if [[ $# -ne 2 ]]; then
  echo "usage: $0 <checkout> <output executable>" >&2
  exit 2
fi
swift build -c release -j 1 --package-path "$1" --product swiftdrawcli
bin="$(swift build -c release --package-path "$1" --show-bin-path)"
args=(-O -I "$bin")
objects=()
# SwiftPM's Swift Build and native build systems use different object layouts.
if [[ -f "$bin/SwiftDraw.o" ]]; then
  for name in SwiftDraw SwiftDrawDOM SwiftDrawWOFF; do objects+=("$bin/$name.o"); done
else
  args+=(-I "$bin/Modules")
  for name in SwiftDraw SwiftDrawDOM SwiftDrawWOFF; do objects+=("$bin/$name.build/"*.swift.o); done
fi
xcrun swiftc "${args[@]}" "${objects[@]}" "$(dirname "$0")/main.swift" -o "$2"
