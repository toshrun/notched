#!/bin/sh
# Builds and tests Notched Measure when the active developer directory has the SwiftUI macros plugin (Xcode),
# else skips with one line. Command Line Tools alone lack the plugin, so the build cannot pass there.
#   sh scripts/measure-check.sh
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
dev=${DEVELOPER_DIR:-$(xcode-select -p 2>/dev/null || true)}
plugin="$dev/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins/libSwiftUIMacros.dylib"
if [ ! -e "$plugin" ]; then
  echo "measure: skipped (Notched Measure needs Xcode; $dev has no SwiftUI macros plugin)"
  exit 0
fi
echo "measure: built and tested (Xcode at $dev)"
cd "$root/apps/Measure"
swift build
swift test
