#!/bin/sh
# Load the published build into one explicitly selected, already booted simulator and restart its
# SpringBoard. Other simulators and the shared Simject tweaks are left alone.
set -eu
if [ "$#" -ne 1 ] || [ "$1" = booted ]; then
    echo "Usage: $0 <simulator-UDID>" >&2
    exit 1
fi
device=$1
project=$(CDPATH='' cd "$(dirname "$0")/.." && pwd -P)
state="$project/.simulator"
[ -f "$state/current/TouchViz.dylib" ] || { echo 'Run make sim-install first.' >&2; exit 1; }

# Depending on the runtime, the job is in the foreground user domain or the system domain.
service_of() {
    for candidate in "user/foreground/$1" "system/$1"; do
        if xcrun simctl spawn "$device" launchctl print "$candidate" >/dev/null 2>&1; then
            printf '%s\n' "$candidate"
            return
        fi
    done
}
service=$(service_of com.apple.SpringBoard)
[ -n "$service" ] || { echo 'No SpringBoard service found on the selected booted simulator.' >&2; exit 1; }

loader="$state/TVZSimulatorLoader.dylib"
temporary=$(mktemp "$state/.loader.XXXXXXXX")
trap 'rm -f "$temporary"' EXIT
xcrun --sdk iphonesimulator clang -arch arm64 -arch x86_64 -mios-simulator-version-min=15.0 \
    -fobjc-arc -Wall -Wextra -Werror -dynamiclib -framework Foundation \
    "-DTVZ_SIMULATOR_RELEASE=@\"$state/current\"" \
    "$project/devkit/SimulatorLoader/TVZSimulatorLoader.m" -o "$temporary"
codesign --force --sign - "$temporary"
mv -f "$temporary" "$loader"
xcrun simctl spawn "$device" launchctl setenv DYLD_INSERT_LIBRARIES "$loader"
xcrun simctl spawn "$device" launchctl setenv __XPC_DYLD_INSERT_LIBRARIES "$loader"

# Restarting backboardd brings SpringBoard back with it and keeps apps following the device
# orientation on newer runtimes; restart SpringBoard directly only if it did not come back.
springboard_pid() {
    xcrun simctl spawn "$device" launchctl print "$service" 2>/dev/null | awk '$1 == "pid" { print $3; exit }'
}
before=$(springboard_pid)
backboard=$(service_of com.apple.backboardd)
restarted=no
if [ -n "$backboard" ]; then
    xcrun simctl spawn "$device" launchctl kickstart -k "$backboard"
    tries=0
    while [ "$tries" -lt 20 ]; do
        now=$(springboard_pid)
        if [ -n "$now" ] && [ "$now" != "$before" ]; then
            restarted=yes
            break
        fi
        sleep 1
        tries=$((tries + 1))
    done
fi
[ "$restarted" = yes ] || xcrun simctl spawn "$device" launchctl kickstart -k "$service"
