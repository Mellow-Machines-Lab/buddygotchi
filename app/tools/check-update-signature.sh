#!/bin/sh
# Check the outgoing and incoming Mac app before replacing an installation.
# Stable signed builds must satisfy each other's designated requirements.
set -eu
[ "$#" -eq 2 ] || { echo "Usage: $0 installed.app candidate.app" >&2; exit 2; }
old=$1
new=$2
fail() {
    echo "Boop update: $1" >&2
    exit 1
}
for app in "$old" "$new"; do
    /usr/bin/codesign --verify --deep --strict "$app" || fail "Invalid signature on $app."
done
identifier() {
    /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Contents/Info.plist"
}
id=$(identifier "$old")
[ -n "$id" ] && [ "$id" = "$(identifier "$new")" ] || fail "Bundle ID changed."
if /usr/bin/codesign -dv "$old" 2>&1 | grep -q '^Signature=adhoc$'; then
    echo "Boop update: previous build was signed ad hoc. macOS may ask for access again." >&2
    exit 0
fi
check() {
    requirement=$(/usr/bin/codesign -d -r- "$1" 2>&1 | sed -n 's/^designated => //p')
    [ -n "$requirement" ] || fail "No designated requirement for $1."
    /usr/bin/codesign --verify --strict -R "=$requirement" "$2" ||
        fail "Signing identity changed. Rebuild with the previous Apple signing identity."
}
check "$old" "$new"
check "$new" "$old"
