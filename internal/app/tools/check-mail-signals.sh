#!/bin/sh
# Compile just the lookup descriptor and in-memory deduplication functions.
set -eu
cd "$(dirname "$0")/../../.."
scratch=$(mktemp -d /tmp/boop-mail.XXXXXXXX)
trap 'rm -f "$scratch/Checks.swift" "$scratch/Checks"; rmdir "$scratch"' EXIT
sed -n '1,2p;/^private struct MailWindow/,$p' app/Boop/MailSignal.swift |
    sed '/    func permission(/,/    static func ids(/{/    static func ids(/!d;}' > "$scratch/Checks.swift"
cat internal/app/tools/MailSignalChecks.swift >> "$scratch/Checks.swift"
if grep -Eq 'sendEvent|AEDeterminePermission|runningApplications|NSAppleScript|UserDefaults' "$scratch/Checks.swift"; then
    echo 'Unexpected live code in fixture' >&2
    exit 1
fi
swiftc -swift-version 6 -parse-as-library "$scratch/Checks.swift" -o "$scratch/Checks"
"$scratch/Checks"
