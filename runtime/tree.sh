#!/bin/bash
# tree.sh DIR: a copy of what the runtime is built from, and then
#   (cd DIR && lyr build --target x64_linux runtime/lyrun.lyr --out lyrun.o)
# The proofs write a universe at the type of the instructions, and the full dialect has no
# place for one there. Nothing else differs from what the proofs read.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p "$1/proof/linux/runtime/decisions"
cp .config.lyr "$1"
cp -R runtime "$1"
cp proof/linux/.config.lyr "$1/proof/linux"
cp proof/linux/runtime/decisions/{rename,run,users}.lyr "$1/proof/linux/runtime/decisions"
sed 's/^let {pub} instruction : type 0 := ($/let {pub} instruction := (/' proof/linux/runtime/programs.lyr >"$1/proof/linux/runtime/programs.lyr"
