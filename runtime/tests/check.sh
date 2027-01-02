#!/bin/bash
# LYR=path/to/lyr runtime/tests/check.sh
# The runtime: what Lyren refuses to build, what the parts without Linux do, and what create
# and start do on a real Linux.
set -uo pipefail
cd "$(dirname "$0")/.."
: "${LYR:?set LYR to the path of lyr}"
work=$(mktemp -d); box="lyrun-check-$$"
trap 'container stop -t 0 "$box" >/dev/null 2>&1; rm -rf "$work"' EXIT
bash tree.sh "$work/tree" || exit 1

build() { (cd "$1" && "$LYR" build --target x64_linux "$2" --out x.o) 2>&1; } # tree, entry
refused() { # title, message, file, line for its imports, sed script for it
  cp -R "$work/tree" "$work/$1"; f="$work/$1/runtime/$3"
  awk -v line="$4" '/^let env/ && !done { print line; done = 1 } { print }' "$work/tree/runtime/$3" | sed "${5:-}" >"$f"
  if cmp -s "$work/tree/runtime/$3" "$f"; then echo "FAIL $1: nothing changed"; return; fi
  if out=$(build "$work/$1" runtime/lyrun.lyr); then echo "FAIL $1: accepted"
  elif grep -qF "$2" <<<"$out"; then echo "ok   refused: $1"
  else echo "FAIL $1: $out"; fi
}
# Lyren lets two modules bind a function of C if its type is the same. So a second way to
# execve or to sethostname would build, and a new binding has to be put on this list by hand.
bindings() {
  got=$(grep -ro 'symbol *:= *"[^"]*"' "$work/tree/runtime" --include='*.lyr' | sed "s|^$work/tree/runtime/||; s/:symbol.*\"\(.*\)\"/ \1/" | LC_ALL=C sort)
  n=$(grep -roh 'foreign' "$work/tree/runtime" --include='*.lyr' | wc -l)
  if [ "$n" -ne "$(wc -l <<<"$got")" ]; then echo "FAIL bindings of C: one is written in another way"
  elif diff "$work/tree/runtime/tests/bindings.txt" - <<<"$got"; then echo "ok   bindings of C: only those on the list"
  else echo "FAIL bindings of C"; fi
}
suite() { if out=$(cd "$work/tree" && "$LYR" test "runtime/tests/$1.lyr" 2>&1); then echo "ok   $1: $(tail -1 <<<"$out")"; else echo "FAIL $1: $out"; fi; }

# One machine for everything that needs Linux. It gets its compiler while Lyren builds.
container run -d --rm --name "$box" --arch amd64 --cap-add ALL -v "$work:/w" alpine:3.22 \
  sh -c 'apk add -q gcc musl-dev && touch /ready; sleep 600' >/dev/null 2>&1
ready() { for _ in $(seq 300); do container exec "$box" test -f /ready 2>/dev/null && return; sleep 0.2; done; echo "FAIL no machine with Linux"; return 1; }
on_linux() { container exec "$box" sh -c "cd '/w/$1' && gcc -static -no-pie x.o -o x && $2" 2>/dev/null; } # tree, command
name() { # title, what comes at the end, sed script for the decision
  cp -R "$work/tree" "$work/$1"; d=proof/linux/runtime/decisions/rename.lyr
  sed "$3" "$work/tree/$d" >"$work/$1/$d"
  out=$(build "$work/$1" runtime/child/tests/name.lyr) || { echo "FAIL $1: $out"; return; }
  ready && on_linux "$1" 'hostname host && timeout 9 ./x; hostname' >"$work/$1/got"
  if diff - "$work/$1/got" <<END
user and uts: 0
user alone: 1
uts alone: 200
nothing new: 200
moved on: 1
maker below: $2
END
  then echo "ok   $1"; else echo "FAIL $1"; fi
}
part() { # tree, entry, title; what it has to say comes in
  cp -R "$work/tree" "$work/$1"; cat >"$work/$1/want"
  out=$(build "$work/$1" "runtime/child/tests/$2.lyr") || { echo "FAIL $3: $out"; return; }
  ready && on_linux "$1" 'timeout 20 ./x' >"$work/$1/got"
  if diff "$work/$1/want" "$work/$1/got"; then echo "ok   $3"; else echo "FAIL $3"; fi
}
users() {
  part users users "only the maps that were asked for" <<END
as asked: 0
another user outside: 200
another user inside: 200
fewer users: 200
other groups: 200
no map: 200
value ()
END
}
limited() {
  part limited run "only a limited program runs" <<END
root with no_new_privs: 7
root without it: 200
a user without capabilities: 7
a user without no_new_privs: 200
a user with capabilities: 200
root with one too many: 200
root with one more open file: 202
value ()
END
}
launch() {
  out=$(build "$work/tree" runtime/lyrun.lyr) || { echo "FAIL build: $out"; return; }
  # A container may mount its /proc only if nothing of ours is hidden.
  ready && container exec "$box" sh -c 'awk "\$5 ~ \"^/proc/\" { print \$5 }" /proc/self/mountinfo | sort -r | while read -r m; do umount "$m"; done'
  ready && out=$(on_linux tree 'sh runtime/tests/launch.sh "$PWD/x"'); echo "${out:-FAIL launch: nothing ran}"
}

# A machine of its own, since containerd would see the processes of the other tests.
containerd() {
  cp -R "$work/tree" "$work/containerd"
  build "$work/containerd" runtime/lyrun.lyr >/dev/null && ready && on_linux containerd true
  out=$(timeout 90 container run --rm --arch amd64 --cap-add ALL -v "$work:/w" alpine:3.22 \
    sh /w/tree/runtime/tests/containerd.sh /w/containerd/x 2>/dev/null)
  echo "${out:-FAIL containerd: nothing ran}"
}

{
  refused "another process sets the name" "no public name rename_myself" starter.lyr 'let env.package.child.name.(rename_myself)' &
  refused "another process runs the program" "no public name execve" creator.lyr 'let env.package.child.program.(execve)' &
  refused "an answer that nobody gave" "no public name checked" child.lyr 'let env.package.child.name.(checked)' &
  refused "a program without the question" "no public name c_execve" child.lyr 'let env.package.child.program.(c_execve)' &
  refused "users that nobody looked at" "no public name seen" child.lyr 'let env.package.child.user.(seen)' &
  refused "any system call" "no public name c_syscall" child.lyr 'let env.package.linux.process.(c_syscall)' &
  refused "a byte to any file" "no public name mouth_at" child.lyr 'let env.package.linux.line.(mouth_at)' &
  refused "hearing where one tells" "Expected ear, found mouth" child.lyr '' 's/told l\.child\.hears/told l.child.tells/' &
  # /proc/sys/kernel/hostname is a file too.
  refused "the child writes a file" "fs.write" child.lyr '' 's|hear_born  *-> ()|hear_born -> filed (fs.write_text "/x" "y")|;s/trouble\.(/&filed, /' &
  refused "a second way to sethostname" "sethostname" child/user.lyr '' 's/symbol := "chdir"/symbol := "sethostname"/' &
  bindings & suite config & suite perform &
  users & limited & containerd &
  # The names change the host of this machine, so one after the other.
  {
    name "the host keeps its name" $'200\nvalue ()\nhost' ''
    # What the first version of the decision did not see: with it the name of the host is lost.
    name "without below the host loses its name" $'0\nvalue ()\ninside' 's/(not below)/(same owner own)/'
    launch
  } &
  wait
} | tee "$work/all"
! grep -q '^FAIL' "$work/all"
