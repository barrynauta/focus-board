#!/bin/bash
# Make the README pictures in docs/ from made-up tasks and events, in a throwaway data folder.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
home=$(mktemp -d)
trap 'rm -rf "$home"' EXIT
FOCUSBOARD_HOME="$home" .build/release/FocusBoard --screenshots docs
