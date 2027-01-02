#!/bin/bash
# LYR is the path of a built lyr. See README.md.
set -uo pipefail
cd "$(dirname "$0")"
: "${LYR:?set LYR to the path of lyr}"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p out
failed=0

pass() { if "${@:2}" >"$work/log" 2>&1; then echo "ok    $1"; else echo "FAIL  $1"; cat "$work/log"; failed=1; fi; }

pass "UTS proofs" bash proof/uts/check.sh
pass "Linux model" bash proof/linux/check.sh
pass "create and start" bash runtime/tests/check.sh
build() { bash runtime/tree.sh "$work/tree" && (cd "$work/tree" && "$LYR" build --target x64_linux runtime/lyrun.lyr --out x.o) && cp "$work/tree/x.o" out/lyrun.o; }
pass "build" build
# observe.sh runs on arm64, where nothing links for x86-64.
link() { container run --rm --arch amd64 -v "$PWD:/w" alpine:3.22 sh -c 'apk add -q gcc musl-dev && gcc -static -no-pie /w/out/lyrun.o -o /w/out/lyrun'; }
pass "link" link
[ $failed = 0 ] || exit 1
container run --rm --arch arm64 --rosetta --cap-add ALL -v "$PWD:/w" alpine:3.22 sh /w/runtime/observe.sh
