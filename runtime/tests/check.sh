#!/bin/bash
# LYR=path/to/lyr runtime/tests/check.sh
# The check of a name in native code: that nothing gets past it, and what it says to a real
# Linux. The decision itself is the file that the proofs read.
set -uo pipefail
cd "$(dirname "$0")/.."
: "${LYR:?set LYR to the path of lyr}"
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT

# The full dialect has no universes. Nothing else differs.
unit() { mkdir "$work/$1"; grep -v universe ../proof/linux/runtime/decisions/rename.lyr >"$work/$1/rename.lyr"; cp linux.lyr name.lyr "$work/$1"; cp tests/name.lyr "$work/$1/main.lyr"; }
build() { (cd "$work/$1" && "$LYR" build --target x64_linux rename.lyr linux.lyr name.lyr main.lyr --out main.o); }
refused() { # title, message, main
  unit "$1"; printf '%b\n' "$3" >"$work/$1/main.lyr"
  if out=$(build "$1" 2>&1); then echo "FAIL $1: accepted"; elif grep -qF "$2" <<<"$out"; then echo "ok   refused: $1"; else echo "FAIL $1: $out"; fi
}
on_linux() { # title, what the last two lines are, sed script for rename.lyr
  unit "$1"; sed -i.bak "$3" "$work/$1/rename.lyr"
  out=$(build "$1" 2>&1) || { echo "FAIL $1: $out"; return; }
  container run --rm --arch amd64 --cap-add ALL -v "$work/$1:/w" alpine:3.22 sh -c 'apk add -q gcc musl-dev && gcc -static -no-pie /w/main.o -o /tmp/c && hostname host && timeout 9 /tmp/c; hostname' 2>/dev/null >"$work/$1/got"
  if diff - "$work/$1/got" <<END
user and uts: 0
user alone: 2
uts alone: 1
nothing new: 1
moved on: 2
maker not seen: 2
maker below: $2
END
  then echo "ok   $1"; else echo "FAIL $1"; fi
}

head='let env.core.(num.(i32, i64, u64), ptr.(unsafe))\n'
{
  refused forged_answer "no public name checked" "${head}let env.name.(checked, set_name)\nlet main :=\n  | () -> with unsafe\n    set_name (checked 0) \"x\" 1" &
  refused second_way_to_the_call "N30" "${head}let env.name.(check_name)\nlet other : u64 -> u64 -> i32 / unsafe := foreign (symbol := \"sethostname\", target := \"x86_64-linux-none\", convention := \"sysv64\", failure := \"infallible\")\nlet main :=\n  | () -> with unsafe\n    other 0 0" &
  refused raw_call "no public name c_syscall" "${head}let env.linux.(c_syscall)\nlet main :=\n  | () -> with unsafe\n    c_syscall 170 0 0 0 0" &
  refused write_to_any_file "no public name wrote" "${head}let env.linux.(wrote)\nlet main :=\n  | () -> with unsafe\n    wrote \"/proc/sys/kernel/hostname\" \"x\" 1" &
  # steps.lyr is the launch of before, and goes in stage 3.
  if [ "$(grep -l foreign ./*.lyr | grep -v steps.lyr | tr '\n' ' ')" = "./linux.lyr ./name.lyr " ]; then echo "ok   C is called from two files"; else echo "FAIL C is called from elsewhere"; fi
  on_linux "the host keeps its name" $'1\nvalue ()\nhost' '' &
  # What the first version of the decision did not see: with it the name of the host is lost.
  on_linux "without below the host loses its name" $'0\nvalue ()\ninside' 's/(not below)/(same owner own)/' &
  wait
} | tee "$work/all"
! grep -q '^FAIL' "$work/all"
