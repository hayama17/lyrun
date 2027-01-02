#!/bin/bash
# LYR=path/to/lyr docs/probe/decision/check.sh
# One decision, rename.lyr, proved on the Linux model and asked about a real Linux. See
# docs/shared-decisions.md.
set -uo pipefail
cd "$(dirname "$0")"
: "${LYR:?set LYR to the path of lyr}"
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
proofs="rename meaning arrival birth protects kernel_differs"
unit() { # a new directory with the model and the proofs
  mkdir -p "$1/decision"; cp -R ../../../proof/linux/{.config.lyr,model,theorems,proofs,examples,runtime} "$1"
  for f in $proofs; do cp "$f.lyr" "$1/decision"; done
}
holds() { if out=$(cd "$work/all" && "$LYR" check --dependent "decision/$1.lyr" 2>&1); then echo "ok   $1"; else echo "FAIL $1: $out"; fi; }
breaks() { # title, sed script for rename.lyr
  unit "$work/$1"; sed "$2" rename.lyr >"$work/$1/decision/rename.lyr"
  cmp -s rename.lyr "$work/$1/decision/rename.lyr" && echo "FAIL $1: nothing changed"
  out=$(cd "$work/$1" && "$LYR" check --dependent decision/protects.lyr 2>&1)
  if grep -q 'decision/meaning.lyr.*error\[E3[78]\]' <<<"$out"; then echo "ok   the proof fails: $1"; else echo "FAIL $1: $out"; fi
}
linux() {
  mkdir "$work/native"; grep -v universe rename.lyr >"$work/native/rename.lyr"; cp look.lyr "$work/native"
  (cd "$work/native" && "$LYR" build --target x64_linux rename.lyr look.lyr --out look.o >/dev/null) || { echo "FAIL look does not build"; return; }
  container run --rm --arch amd64 --cap-add ALL -v "$work/native:/w" alpine:3.22 sh -c 'apk add -q gcc musl-dev && gcc -static -no-pie /w/look.o -o /tmp/c && hostname host && timeout 9 /tmp/c; hostname' 2>/dev/null >"$work/got"
  if diff - "$work/got" <<'END'
user and uts: 0
user alone: 2
uts alone: 1
nothing new: 1
moved on: 2
maker not seen: 2
uts alone, not asked: 0
value ()
host
END
  then echo "ok   the same decision on Linux"; else echo "FAIL the same decision on Linux"; fi
}
unit "$work/all"
{
  for f in $proofs; do holds "$f" & done
  breaks "the owner is not asked" 's/both (not (same own maker)) (same owner own)/not (same own maker)/' &
  breaks "the maker is not asked" 's/both (not (same own maker)) (same owner own)/same owner own/' &
  breaks "the answer is turned around" 's/not (same own maker)/same own maker/' &
  linux &
  wait
} | tee "$work/out"
! grep -q '^FAIL' "$work/out"
