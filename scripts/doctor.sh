#!/bin/bash
# Local checks only. No credentials, provider requests or dictionary entries.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# -gt 0 ]]; then
    echo "Usage: scripts/doctor.sh"
    [[ "$1" == --help ]] && exit 0
    exit 2
fi
fail() { echo "MacDict: $*" >&2; exit 1; }
[[ "$(uname -s)" == Darwin ]] || fail "macOS 14 or later is required."
os=$(sw_vers -productVersion)
[[ "$(echo "$os" | cut -d. -f1)" -ge 14 ]] || fail "macOS 14 or later is required (found $os)."
echo "macOS $os ($(uname -m))"
xcode-select -p >/dev/null 2>&1 || fail "Install the Apple Command Line Tools with xcode-select --install, then retry."
for tool in swift clang codesign plutil ditto; do
    command -v "$tool" >/dev/null || fail "$tool is missing. Check your Apple developer tools."
done
swift_version=$(swift --version) || fail "Swift failed to start. Check xcode-select -p."
echo "$swift_version" | sed -n '1p'
major=$(echo "$swift_version" | sed -nE 's/.*Swift version ([0-9]+).*/\1/p' | sed -n '1p')
[[ "$major" =~ ^[0-9]+$ && "$major" -ge 6 ]] || fail "Select a Swift 6 or later toolchain."
xcrun --sdk macosx --show-sdk-path >/dev/null || fail "Select a developer directory with a macOS SDK."
for cli in codex claude; do
    if command -v "$cli" >/dev/null 2>&1; then
        echo "$cli found on PATH (optional, login not checked)"
    else
        echo "$cli absent from PATH (optional)"
    fi
done

# Reuse the app's shim. Compile in a disposable directory instead of building the whole package.
tmp=$(mktemp -d "${TMPDIR:-/tmp}/macdict-doctor.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
clang -I Sources/DictionaryShim/include Sources/DictionaryShim/DictionaryShim.c \
    -framework CoreServices -framework CoreFoundation -x c - -o "$tmp/check" <<'C'
#include "DictionaryShim.h"
#include <stdio.h>
static int contains(CFArrayRef list, CFStringRef id) {
    if (!list) return 0;
    for (CFIndex i = 0; i < CFArrayGetCount(list); ++i) {
        CFDictionaryRef entry = CFArrayGetValueAtIndex(list, i);
        CFStringRef key = CFDictionaryGetValue(entry, CFSTR("identifier"));
        if (key && CFEqual(key, id)) return 1;
    }
    return 0;
}
int main(void) {
    CFArrayRef active = MDCopyDictionaries(true);
    CFArrayRef available = MDCopyDictionaries(false);
    CFStringRef ids[] = { CFSTR("com.apple.dictionary.ko-en.NewAce"), CFSTR("com.apple.dictionary.ko.NewAce"), CFSTR("com.apple.dictionary.NOAD") };
    const char *names[] = { "Korean–English", "Korean", "New Oxford American Dictionary" };
    for (int i = 0; i < 3; ++i)
        printf("%s: %s\n", names[i], contains(active, ids[i]) ? "active" :
            contains(available, ids[i]) ? "available, not active" : "not detected");
    if (active) CFRelease(active);
    if (available) CFRelease(available);
    return 0;
}
C
"$tmp/check"
echo "To enable a missing dictionary, open Dictionary → Settings, select it and wait for the download."
