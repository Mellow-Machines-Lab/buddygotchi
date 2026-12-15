#!/bin/bash
# The app uses a generated runner. SwiftPM's "swift test" alone runs none of it.
set -euo pipefail
cd "$(dirname "$0")/../../.."
unset BOOP_TEST_SHARD BOOP_TEST_FILTER
python3 characters/charactergen.py --stage
python3 internal/app/tools/gen-test-runner.py
swift build --explicit-target-dependency-import-check error --product BoopTests
log=$(mktemp)
trap 'rm -f "$log"' EXIT
for suite in ClientCompatibilityTests CodexDesktopReaderTests CodexDesktopDisplayTests CodexAttentionTests ReplayTests; do
    BOOP_TEST_FILTER="$suite." .build/debug/BoopTests 2>&1 | tee "$log"
    grep -Eq '^[^0-9]*[1-9][0-9]* passed, 0 skipped' "$log" || {
        echo "Missing or skipped tests in $suite" >&2
        exit 1
    }
    if [[ "$suite" == ClientCompatibilityTests ]]; then
        for client in ClaudeCodeCLI ClaudeCodeDesktop CodexCLI CodexDesktop; do
            grep -Fxq "▶ $suite.test$client" "$log" || {
                echo "Missing required client test for $client" >&2
                exit 1
            }
        done
    fi
done
