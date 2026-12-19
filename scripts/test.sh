#!/bin/sh
# Command Line Tools ship swift-testing outside the default search path.
# Serial: some tests share state (the last scroll), and the whole run takes seconds.
set -e
cd "$(dirname "$0")/.."
D="$(xcode-select -p)/Library/Developer"
if [ -d "$D/Frameworks/Testing.framework" ]; then
  exec swift test -Xswiftc -F -Xswiftc "$D/Frameworks" -Xlinker -F -Xlinker "$D/Frameworks" \
    -Xlinker -rpath -Xlinker "$D/Frameworks" -Xlinker -rpath -Xlinker "$D/usr/lib" --no-parallel "$@"
fi
exec swift test --no-parallel "$@"
