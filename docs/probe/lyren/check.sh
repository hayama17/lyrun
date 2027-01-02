#!/bin/bash
# LYR=path/to/lyr docs/probe/lyren/check.sh
# What the design of lyrun takes from Lyren, and what it found missing. A refusal that turns
# into a success is a FAIL too: then a part of the design can become simpler.
set -uo pipefail
cd "$(dirname "$0")"
: "${LYR:?set LYR to the path of lyr}"
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
cp ./*.lyr "$work"
# In the full dialect a type with ": type 0" hides its constructors, and the dependent one
# asks for it. Nothing else differs between the two forms of the programs.
sed 's/^let {pub} instruction : type 0 := ($/let {pub} instruction := (/; /universe/d' \
  ../../../proof/linux/runtime/programs.lyr >"$work/programs.lyr"
cd "$work"

works() { # title, expected output, files
  out=$("$LYR" run "${@:3}" 2>&1 | grep -v '^value ()$' | tr -s '\n ' ' ')
  if [ "$out" = "$2 " ] && "$LYR" build --target x64_linux "${@:3}" --out "$1.o" >/dev/null 2>&1; then echo "ok   $1"; else echo "FAIL $1: $out"; fi
}
refused() { # title, message, command
  out=$("${@:3}" 2>&1); code=$?
  if [ $code -ne 0 ] && grep -qF "$2" <<<"$out"; then echo "ok   refused: $1"; else echo "FAIL $1: $out"; fi
}
misuse() { # title, message, body of child
  B=$3 perl -0pe 's/run \(lock_down \(set_name \(hear_mapped p\)\)\)/$ENV{B}/' typed_steps.lyr >"$1.lyr"
  refused "$1" "$2" "$LYR" check "$1.lyr"
}
linux() {
  "$LYR" build --target x64_linux programs.lyr whole.lyr --out whole.o >/dev/null || echo "FAIL whole does not build"
  out=$(container run --rm --arch amd64 --cap-add ALL -v "$work:/w" alpine:3.22 sh -c 'apk add -q gcc musl-dev && gcc -static -no-pie /w/whole.o -o /tmp/c && hostname host && timeout 9 /tmp/c; hostname' 2>/dev/null | tr '\n' '|')
  if [ "$out" = 'inside|create ends with 0|value ()|host|' ]; then echo "ok   the whole launch on Linux, without C of our own"; else echo "FAIL whole: $out"; fi
}

{
works linear_phases " 7 8 12 13 ends with 0 7 8 ends with 1" typed_steps.lyr &
works program_of_any_length " 20 19 18 17 16 15 99 ends with 1" data_program.lyr &
works shared_program_in_an_array "7, 206" programs.lyr table.lyr &
works config_to_program "8 instructions 7 instructions needs a user namespace not supported not supported no JSON" programs.lyr config.lyr &
misuse skipped_step "Expected linear locked, found linear named" 'run (set_name (hear_mapped p))' &
misuse second_run "An earlier use moved q" '(let q := lock_down (set_name (hear_mapped p)); run q; run q)' &
misuse never_run "A linear value is left unused" '(let q := lock_down (set_name (hear_mapped p)); ())' &
refused shared_program_on_the_heap "This needs memory" "$LYR" check programs.lyr heap.lyr &
refused proof_by_comptime "Nothing proves that this value meets" "$LYR" check programs.lyr comptime.lyr &
refused elim_in_the_full_dialect "unsupported generic" "$LYR" check --dialect full choice_elim.lyr &
refused clauses_in_the_dependent_dialect "error[E31]" "$LYR" check --dependent choice_clauses.lyr &
refused slice_to_c "unsupported" "$LYR" build --target x64_linux foreign_slice.lyr --out s.o &
linux &
wait
} | tee "$work/all"
! grep -q '^FAIL' "$work/all"
