#!/bin/sh
# Publish a signed simulator build into the workspace and point the shared Simject settings entry at it.
# The tweak itself is loaded per device by devkit/sim-restart.sh, never from the shared directory.
set -eu
cd "$(dirname "$0")/.."
project=$(pwd -P)
objects=${1:?Usage: sim-install.sh <object-directory>}
root=/opt/simject
state="$project/.simulator"
tweak=TouchViz
pane=TVZPrefs
[ "$(id -u)" -ne 0 ] || { echo 'Run sim-install without sudo.' >&2; exit 1; }
[ -f "$objects/$tweak.dylib" ] && [ -d "$objects/$pane.bundle" ] || {
    echo "No simulator build in $objects." >&2
    exit 1
}

# Keep prior releases intact: running processes may still use their bundle resources.
mkdir -p "$state/releases"
release=$(mktemp -d "$state/releases/build.XXXXXXXX")
link="$state/.current-$$"
published=no
cleanup() {
    rm -f "$link"
    if [ "$published" = no ]; then rm -rf "$release"; fi
}
trap cleanup EXIT
mkdir -p "$release/PreferenceBundles" "$release/PreferenceLoader/Preferences/$pane"
cp -R Frameworks/_Simulator/RevealServer.framework "$release/RevealServer.framework"
codesign --force --sign - "$release/RevealServer.framework"
cp "$objects/$tweak.dylib" "$release/$tweak.dylib"
codesign --force --sign - "$release/$tweak.dylib"
codesign --verify --strict "$release/$tweak.dylib"
cp -R "$objects/$pane.bundle" "$release/PreferenceBundles/$pane.bundle"
codesign --force --sign - "$release/PreferenceBundles/$pane.bundle"
codesign --verify --strict "$release/PreferenceBundles/$pane.bundle"
entry="PreferenceLoader/Preferences/$pane/Root.plist"
cp "$pane/layout/Library/$entry" "$release/$entry"
# Settings on the iOS 26 simulator resolves the pane under the runtime root, a sealed read-only
# volume. A bundle path that first climbs to "/" names the same bundle on the host and under that root.
climb=$(printf '../%.0s' $(seq 1 32))
plutil -insert entry.bundlePath -string "/${climb}opt/simject/PreferenceBundles/$pane.bundle" "$release/$entry"
plutil -lint "$release/$entry" >/dev/null

# macOS -h replaces the current symlink itself, never its target directory.
ln -s "releases/$(basename "$release")" "$link"
mv -fh "$link" "$state/current"
published=yes

# PreferenceLoader enumerates subpaths without following directory symlinks: its directory stays
# real and only the plist is a link.
if [ ! -f "$root/PreferenceLoader.dylib" ]; then
    echo "Published. No PreferenceLoader in $root: the settings pane will not appear."
    exit 0
fi
for path in "PreferenceBundles/$pane.bundle" "$entry"; do
    target="$state/current/$path"
    if [ -L "$root/$path" ] && [ "$(readlink "$root/$path")" = "$target" ]; then
        continue
    fi
    if ! { mkdir -p "$(dirname "$root/$path")" && rm -rf "$root/$path" && ln -s "$target" "$root/$path"; } 2>/dev/null; then
        echo "Published, but $root is not writable. Link the settings pane once:" >&2
        printf '  sudo mkdir -p "%s" && sudo ln -sfn "%s" "%s"\n' "$(dirname "$root/$path")" "$target" "$root/$path" >&2
        exit 1
    fi
done
echo 'Published. Run devkit/sim-restart.sh <UDID> on the intended booted simulator.'
