#!/bin/sh
# The complete editor is already in this archive. No elevated access needed.
set -eu
base=$(CDPATH= cd -P "$(dirname "$0")" && pwd)
editor="$base/Files/@EDITOR@"
if [ ! -x "$editor" ]; then
    printf '%s\n' 'Extract the whole archive using a tool that preserves executable permissions.' >&2
    exit 1
fi
cd "$base"
exec "$editor" --headless --path "$base/Files/Project" --script "$base/Files/install.gd" -- "$@"
