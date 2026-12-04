#!/usr/bin/env bash
set -euo pipefail

ROOT="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
OUT="$ROOT/out"
ANALYSIS="$ROOT/analysis"
API=29

find_ndk() {
    local ndk

    for ndk in \
        "${ANDROID_NDK_HOME:-}" \
        "${ANDROID_NDK_ROOT:-}" \
        "${HOME:-}"/Android/Sdk/ndk/* \
        "${HOME:-}/Android/Sdk/ndk-bundle"; do
        if [ ! -d "$ndk" ]; then
            continue
        fi
        if [ -n "$(find "$ndk/toolchains/llvm/prebuilt" -path "*/bin/aarch64-linux-android${API}-clang" -type f -print -quit 2>/dev/null)" ]; then
            printf '%s\n' "$ndk"
            return 0
        fi
    done
}

find_ndk_tool() {
    local tool="$1"
    find "$NDK/toolchains/llvm/prebuilt" -path "*/bin/$tool" -type f -print -quit
}

NDK="$(find_ndk || true)"
if [ -z "$NDK" ]; then
    cat >&2 <<EOF
error: no Android NDK with aarch64-linux-android${API}-clang was found.

Set ANDROID_NDK_HOME or ANDROID_NDK_ROOT, or install an NDK under:
  \$HOME/Android/Sdk/ndk/<version>
EOF
    exit 1
fi

CLANG="$(find_ndk_tool "aarch64-linux-android${API}-clang")"
LLVM_READELF="$(find_ndk_tool llvm-readelf)"

if [ -z "$CLANG" ]; then
    echo "error: found NDK at $NDK, but aarch64-linux-android${API}-clang is missing" >&2
    exit 1
fi

if [ -z "$LLVM_READELF" ]; then
    LLVM_READELF="$(command -v llvm-readelf || true)"
fi

if [ -z "$LLVM_READELF" ]; then
    echo "error: llvm-readelf was not found in the NDK or PATH" >&2
    exit 1
fi

mkdir -p "$OUT" "$ANALYSIS"

cat > "$OUT/android_socket_compat.c" <<'EOF'
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>

int hxt_local_init_get_control_socket(const char *name)
{
    char env_name[128];
    char *value;
    char *end;
    long fd;

    if(!name || !*name) {
        errno = EINVAL;
        return -1;
    }

    snprintf(env_name, sizeof(env_name), "ANDROID_SOCKET_%s", name);
    value = getenv(env_name);
    if(!value || !*value) {
        errno = ENOENT;
        return -1;
    }

    errno = 0;
    fd = strtol(value, &end, 10);
    if(errno || *end || fd < 0) {
        errno = EINVAL;
        return -1;
    }

    return (int)fd;
}
EOF

SOURCES=(
    "$ROOT/hx-touchd-debug.c"
    "$ROOT/mtfw/eplist.c"
    "$ROOT/mtfw/mtfw.c"
    "$ROOT/mtfw/qdict.c"
    "$ROOT/mtfw/syscfg.c"
    "$ROOT/mxml-3.1/mxml-attr.c"
    "$ROOT/mxml-3.1/mxml-entity.c"
    "$ROOT/mxml-3.1/mxml-file.c"
    "$ROOT/mxml-3.1/mxml-get.c"
    "$ROOT/mxml-3.1/mxml-index.c"
    "$ROOT/mxml-3.1/mxml-node.c"
    "$ROOT/mxml-3.1/mxml-private.c"
    "$ROOT/mxml-3.1/mxml-search.c"
    "$ROOT/mxml-3.1/mxml-set.c"
    "$ROOT/mxml-3.1/mxml-string.c"
    "$OUT/android_socket_compat.c"
)

COMMON_CFLAGS=(
    -Dinit_get_control_socket=hxt_local_init_get_control_socket \
    -I"$ROOT/mtfw" \
    -I"$ROOT/mxml-3.1" \
    -O2 \
    -Wall \
    -Wextra \
)

"$CLANG" \
    --target=aarch64-linux-android"$API" \
    "${COMMON_CFLAGS[@]}" \
    -fPIE \
    -pie \
    -mbranch-protection=none \
    "${SOURCES[@]}" \
    -pthread \
    -Wl,-z,max-page-size=16384 \
    -Wl,-z,common-page-size=16384 \
    -Wl,--pack-dyn-relocs=none \
    -Wl,--hash-style=sysv \
    -Wl,--no-rosegment \
    -Wl,--build-id=none \
    -o "$OUT/hx-touchd-debug-16k"

"$LLVM_READELF" -h -l -d -n -r "$OUT/hx-touchd-debug-16k" > "$ANALYSIS/hx-touchd-debug-16k-elf.txt"

echo "built $OUT/hx-touchd-debug-16k"
echo "wrote $ANALYSIS/hx-touchd-debug-16k-elf.txt"

echo "LOAD segments for $OUT/hx-touchd-debug-16k:"
"$LLVM_READELF" -l "$OUT/hx-touchd-debug-16k" | awk '
    /^  LOAD/ {
        printf "  offset=%s vaddr=%s align=%s\n", $2, $3, $NF
    }
'
