#!/bin/sh
# Exercise the Settings model with no EventKit, Mail, persisted defaults or account.
set -eu
cd "$(dirname "$0")/../../.."
scratch=$(mktemp -d /tmp/boop-review.XXXXXXXX)
trap 'rm -f "$scratch/Model.swift" "$scratch/Checks"; rmdir "$scratch"' EXIT
{
    echo 'import Combine'
    sed -n '/^@MainActor$/,/^}$/p' app/Boop/Views/CalendarReview.swift | sed '/^}$/q'
} > "$scratch/Model.swift"
swiftc -swift-version 6 -parse-as-library "$scratch/Model.swift" \
    internal/app/tools/CalendarReviewChecks.swift -o "$scratch/Checks"
"$scratch/Checks"
