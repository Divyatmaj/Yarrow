#!/bin/sh
# Runs the tests. With only the command line tools installed, incremental builds can lose
# the Swift Testing macro plug-in, so its folder is passed explicitly when it exists.
set -eu
cd "$(dirname "$0")/.."
PLUGINS="$(xcode-select -p)/usr/lib/swift/host/plugins/testing"
if [ -d "$PLUGINS" ]; then
  exec swift test -Xswiftc -plugin-path -Xswiftc "$PLUGINS" "$@"
fi
exec swift test "$@"
