#!/bin/bash
# Blender 3.6's macOS GHOST backend checks for the presence of this variable.
# Only this process and its children request Apple's generic float renderer.
set -eu
cd "$(dirname "$0")"
export BLENDER_SOFTWAREGL=1
exec bash "./Blender OpenGL.command" "$@"
