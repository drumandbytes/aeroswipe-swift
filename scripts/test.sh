#!/bin/bash
# swift test, with the swift-testing macro plugin loaded by hand. With only the Command Line Tools, the explicit-module
# build often leaves it out of the test target's compile: "plugin for module 'TestingMacros' not found".
# Usage: scripts/test.sh [swift test arguments]
set -euo pipefail
plugin="$(dirname "$(xcrun --find swift)")/../lib/swift/host/plugins/testing/libTestingMacros.dylib"
if [[ -f "$plugin" ]]; then
    set -- -Xswiftc -load-plugin-library -Xswiftc "$plugin" "$@"
fi
exec swift test "$@"
