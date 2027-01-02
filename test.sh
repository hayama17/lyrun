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
# The message has to match, or a typo in the case would count as a refusal.
refuse() {
  if "${@:3}" >"$work/log" 2>&1; then echo "FAIL  $1: accepted"; failed=1
  elif grep -qF "$2" "$work/log"; then echo "ok    $1"
  else echo "FAIL  $1: refused for another reason"; cat "$work/log"; failed=1; fi
}

pass "proof holds" "$LYR" check --dependent proof/launch.lyr
sed 's/: launch_transition confined running/: launch_transition rooted running/' proof/launch.lyr >"$work/hole.lyr"
refuse "proof fails if exec may skip confine" "error[E37]" "$LYR" check --dependent "$work/hole.lyr"

# Apart from the package in runtime/, where they would have other names.
cp runtime/steps.lyr runtime/main.lyr "$work"
pass "UTS proofs" bash proof/uts/check.sh
pass "Linux model" bash proof/linux/check.sh

misuse() {
  printf 'let env.core.ptr.(unsafe)\nlet env.steps.(%s)\n\nlet main :=\n  | () -> with unsafe\n%b\n' "$3" "$4" >"$work/case.lyr"
  refuse "$1" "$2" "$LYR" build --target x64_linux "$work/steps.lyr" "$work/case.lyr" --out "$work/case.o"
}
misuse "exec without confine" "Expected linear confined, found linear rooted" \
  "exec, isolate, pivot" "    exec (pivot (isolate ()))"
misuse "forged stage" "no public name locked" \
  "exec, locked" "    exec (linear (locked 0))"
misuse "stage used twice" "An earlier use moved a" \
  "confine, exec, isolate, pivot" "    let a := isolate ()\n    let b := pivot a\n    exec (confine (pivot a))"
misuse "stage left unused" "A linear value is left unused" \
  "isolate, pivot" "    let a := pivot (isolate ())\n    0"

pass "create and start" bash runtime/tests/check.sh
pass "build" "$LYR" build --target x64_linux "$work/steps.lyr" "$work/main.lyr" --out out/lyrun.o
build_oci() { bash runtime/tree.sh "$work/tree" && (cd "$work/tree" && "$LYR" build --target x64_linux runtime/lyrun.lyr --out x.o) && cp "$work/tree/x.o" out/lyrun-oci.o; }
pass "build for create and start" build_oci
[ $failed = 0 ] || exit 1
container run --rm --arch amd64 --cap-add ALL -v "$PWD:/w" alpine:3.22 sh /w/runtime/check.sh || exit 1
container run --rm --arch arm64 --rosetta --cap-add ALL -v "$PWD:/w" alpine:3.22 sh /w/runtime/observe.sh
