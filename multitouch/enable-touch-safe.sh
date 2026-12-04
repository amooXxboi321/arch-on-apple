#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
ANDROID_SERIAL=${ANDROID_SERIAL:-}
D10_MTPROPS=${D10_MTPROPS:-}
EXPECTED_SIZE=116415
EXPECTED_HASH=830e2404693ac52bd9b96fa34b2deb5b4626e4b5f2fde1e74b9ad43d44bed1ad

usage() {
    printf 'usage: %s --android-serial SERIAL --d10-mtprops FILE\n' "$0" >&2
}

while (( $# )); do
    case $1 in
        --android-serial) [[ $# -ge 2 ]] || { usage; exit 2; }; ANDROID_SERIAL=$2; shift 2 ;;
        --d10-mtprops) [[ $# -ge 2 ]] || { usage; exit 2; }; D10_MTPROPS=$2; shift 2 ;;
        *) usage; exit 2 ;;
    esac
done

[[ -n $ANDROID_SERIAL && -n $D10_MTPROPS ]] || { usage; exit 2; }
BIN="$ROOT/hx-touchd-debug-16k"
[[ -x $BIN ]] || { printf 'error: touch daemon is missing\n' >&2; exit 1; }
[[ -f $D10_MTPROPS ]] || { printf 'error: supplied metadata file is missing\n' >&2; exit 1; }
[[ $(stat -c '%s' -- "$D10_MTPROPS") == "$EXPECTED_SIZE" ]] || {
    printf 'error: supplied metadata has the wrong size\n' >&2
    exit 1
}
actual_hash=$(sha256sum -- "$D10_MTPROPS")
actual_hash=${actual_hash%% *}
[[ $actual_hash == "$EXPECTED_HASH" ]] || {
    printf 'error: supplied metadata has the wrong SHA-256\n' >&2
    exit 1
}

ADB=(adb -s "$ANDROID_SERIAL")
"${ADB[@]}" wait-for-device
"${ADB[@]}" root >/dev/null 2>&1 || true
"${ADB[@]}" wait-for-device
"${ADB[@]}" push "$BIN" /data/local/tmp/hx-touchd-debug-16k >/dev/null
"${ADB[@]}" push "$D10_MTPROPS" /data/local/tmp/D10.real.mtprops >/dev/null

"${ADB[@]}" shell sh -s <<'DEVICE'
set -eu
BIN=/data/local/tmp/hx-touchd-debug-16k
FW=/data/local/tmp/D10.real.mtprops
PIDFILE=/data/local/tmp/hx-touch-once.pid
TEMP=$(cat /sys/class/power_supply/battery/temp 2>/dev/null || true)

case "$TEMP" in
    ''|*[!0-9]*) ;;
    *)
        if [ "$TEMP" -ge 350 ]; then
            echo "STOPPED: phone is too warm"
            exit 1
        fi
        ;;
esac

if [ ! -L /sys/bus/spi/devices/spi2.0/driver ]; then
    for DRIVER in /sys/bus/spi/drivers/*; do
        NAME=${DRIVER##*/}
        case "$NAME" in
            *hx*|*touch*) echo spi2.0 > "$DRIVER/bind" 2>/dev/null || true; break ;;
        esac
    done
    sleep 2
fi

[ -e /dev/hx-touch ] || { echo "ERROR: /dev/hx-touch is unavailable"; exit 2; }
chmod 755 "$BIN"
stop hx-touchd 2>/dev/null || setprop ctl.stop hx-touchd || true
if [ -f "$PIDFILE" ]; then
    OLD_PID=$(cat "$PIDFILE" 2>/dev/null || true)
    [ -z "$OLD_PID" ] || kill "$OLD_PID" 2>/dev/null || true
fi
rm -f "$PIDFILE"
nohup "$BIN" --firmware-irq-timeout-ms 500 C1F5D,2 "$FW" /dev/block/nvme0n3 \
    >/dev/null 2>&1 &
PID=$!
echo "$PID" > "$PIDFILE"
sleep 6
kill -0 "$PID" 2>/dev/null || { rm -f "$PIDFILE"; echo "ERROR: touch initialisation stopped"; exit 3; }
echo "SUCCESS: multitouch is enabled once"
DEVICE
