#!/bin/bash
# Build locally without sudo, downloads, provider calls or application launches.
set -euo pipefail
cd "$(dirname "$0")/.."
usage() { echo "Usage: scripts/setup.sh [--install]"; }
fail() { echo "MacDict: $*" >&2; exit 1; }
install=0
case "$*" in
    "") ;;
    --install) install=1 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
esac
bundle_id=org.macdict.community
plist() { /usr/libexec/PlistBuddy -c "Print :$2" "$1/Contents/Info.plist"; }
managed() {
    [[ ! -L "$1" && -d "$1" && $(plist "$1" CFBundleIdentifier) == "$bundle_id" ]] ||
        fail "Refusing to replace an unrelated file, symlink or application at $1."
}
verify() {
    codesign --verify --deep --strict "$1" &&
        [[ $(plist "$1" CFBundleIdentifier) == "$bundle_id" ]] &&
        [[ $(plist "$1" CFBundleVersion) == "$build" ]] &&
        cmp -s "$signed" "$1/Contents/MacOS/MacDict"
}
check_target() {
    if [[ -e "$dest" || -L "$dest" ]]; then
        managed "$dest"
        if /usr/sbin/lsof -t "$dest/Contents/MacOS/MacDict" >/dev/null 2>&1; then
            fail "Quit MacDict Community before updating. The installed app is unchanged."
        fi
    fi
}
dest="$HOME/Applications/MacDict Community.app"
if (( install )); then check_target; fi
scripts/doctor.sh
swift build --configuration release --product MacDict
binary="$(swift build --configuration release --show-bin-path)/MacDict"
[[ -x "$binary" ]] || fail "Release executable missing."
version=$(tr -d '[:space:]' < Packaging/VERSION)
[[ "$version" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]] || fail "Invalid Packaging/VERSION."
build=$(date +%Y%m%d.%H%M%S)
mkdir -p build
tmp=$(mktemp -d build/.macdict.XXXXXXXX)
stage=''
cleanup() {
    rm -rf "$tmp"
    if [[ -n "$stage" ]]; then rm -rf "$stage"; fi
}
trap cleanup EXIT
app="$tmp/MacDict.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/MacDict"
sed -e "s/@VERSION@/$version/g" -e "s/@BUILD@/$build/g" Packaging/Info.plist > "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"
codesign --force --options runtime --sign - --identifier "$bundle_id" "$app"
signed="$tmp/signed"
cp "$app/Contents/MacOS/MacDict" "$signed"
verify "$app" || fail "Signed bundle verification failed."
out=build/MacDict.app
if [[ -e "$out" || -L "$out" ]]; then
    managed "$out"
    /usr/sbin/lsof -t "$out/Contents/MacOS/MacDict" >/dev/null 2>&1 && fail "Quit the app running from build/ first."
    mv "$out" "$tmp/previous.app"
fi
mv "$app" "$out"
echo "Verified $PWD/$out ($version, build $build, ad-hoc signature)."
if (( !install )); then exit 0; fi

mkdir -p "$HOME/Applications"
stage=$(mktemp -d "$HOME/Applications/.macdict.XXXXXXXX")
ditto "$out" "$stage/MacDict.app"
verify "$stage/MacDict.app" || fail "The installation copy failed verification."
check_target
backup=''
if [[ -d "$dest" ]]; then
    backups="$HOME/Library/Application Support/MacDict Community/Backups"
    mkdir -p "$backups"
    folder=$(mktemp -d "$backups/$build.XXXXXXXX")
    backup="$folder/MacDict Community.app"
    mv "$dest" "$backup"
    echo "Previous app backed up to $backup"
fi
if ! mv "$stage/MacDict.app" "$dest" || ! verify "$dest"; then
    if [[ -d "$dest" ]]; then mv "$dest" "$stage/failed.app"; fi
    if [[ -n "$backup" ]]; then mv "$backup" "$dest"; fi
    fail "Installation failed. Previous installation state restored."
fi
echo "Installed and verified $dest"
