#!/bin/sh
# Writes Tests/Support/BezelPathFixture.swift: a 14-inch MacBook Pro's display outline as NSScreen.bezelPath
# reports it, SYNTHESIZED from the table in issue #109 (the issue gives the fitted numbers, not Apple's bytes). The
# generator is Tests/NotchedDesignTests/BezelFixtureGenerator.swift; it runs only with NOTCHED_BEZEL_FIXTURE set.
# Replace the fixture with the real element dump of corner-probe.swift on a Mac17,2 when there is one; the tests stay.
set -eu
cd "$(dirname "$0")/../.."
out="$PWD/Tests/Support/BezelPathFixture.swift"
NOTCHED_BEZEL_FIXTURE="$out" swift test -c release --filter BezelFixtureGenerator
swift format format -i "$out"
echo "wrote $out"
