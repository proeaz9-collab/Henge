#!/bin/bash
# Makes ../Blender-Metal.command from head.sh and tier2.c. Needs zig (ZIG="python3 -m ziglang" for the pip one).
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
${ZIG:-zig} cc -target aarch64-macos.13.0 -shared -Os -s -Wall -Wextra -Wl,-install_name,@rpath/henge-tier2.dylib -o "$tmp/tier2.dylib" tier2.c
{ cat head.sh; gzip -9n < "$tmp/tier2.dylib" | base64 -w 76; } > ../Blender-Metal.command
chmod +x ../Blender-Metal.command
