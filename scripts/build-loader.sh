#!/usr/bin/env bash
# Build the PongoOS USB loader (libusb).
set -euo pipefail
cd "$(dirname "$0")/.."

mkdir -p out
cc -O2 -Wall -Wextra -o out/pongo-linux loader/pongo-linux.c $(pkg-config --cflags --libs libusb-1.0)
echo "loader: out/pongo-linux"
