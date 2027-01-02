#!/bin/bash
# LYR=path/to/lyr records/check.sh
# The records of real runs agree with the model of Linux, and records that are wrong do not.
# runtime/observe.sh makes the same records again and compares.
set -uo pipefail
cd "$(dirname "$0")/.."
: "${LYR:?set LYR to the path of lyr}"
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
cp -R .config.lyr model examples records "$work"
cd "$work" || exit 1

# The claims about a record are too much for one file, so each gets a file that ends after the
# call that it is about.
each_claim() {
  local claim i
  for claim in $(sed -nE 's/^let (call_[0-9]+_[a-z_]+) .*/\1/p' "$1.all"); do
    i=${claim#call_}; i=${i%%_*}
    sed -E "/^let call_[0-9]+_/{/^let $claim /!d;};/^let now_$((i + 1)) /,\$d" "$1.all" >"$1"
    "$LYR" check --dependent "$1" || return 1
  done
}

# title, record, what must fail or nothing, sed script that makes the record wrong
record() {
  local made; made="records/made_$(tr -c 'a-z\n' _ <<<"$1").lyr"
  sed "${4:-}" "records/$2.txt" >"$made.txt"
  if [ -n "${4:-}" ] && cmp -s "records/$2.txt" "$made.txt"; then echo "FAIL  record: $1: nothing changed"; return; fi
  local said; said=$(awk -f records/read.awk "$made.txt" "$made.txt" 2>&1 >"$made.all" && each_claim "$made" 2>&1)
  local code=$? line what; line=$(sed -nE '1s/^[^:]*:([0-9]+):[0-9]+ +error\[E3[78]\].*/\1/p' <<<"$said")
  # The claim at that line, or else what read.awk says.
  what=$([ -n "$line" ] && sed -nE "${line}s/^let ([a-z_0-9]+) .*/\1/p" "$made" || sed -nE '1s/^[^:]*:[0-9]+: //p' <<<"$said")
  if [ "$code" = 0 ] && [ -z "$3" ]; then echo "ok    record: $1"
  elif [ "$code" != 0 ] && [ -n "$3" ] && [ "$what" = "$3" ]; then echo "ok    wrong record: $1: $3"
  else echo "FAIL  record: $1: ${what:-accepted}"; echo "$said"; fi
}

{
  record "create and start" create-and-start "" &
  record "a name of its own, written twice" other-writes "" &
  record "Linux makes no namespace" no-namespace "" &
  # Linux and the model agree here, and it is still the name of the host that is asked for.
  record "the name of the host, refused by Linux" refused-rename call_2_spares_the_first &

  host='uts0="host"@user0'; at=user0,uts0,net0,mount0,ipc0,pid0; in="$at -> $at"
  record "the host is renamed and gets its name back before the launch" create-and-start call_1_spares_the_first "/^names/a\\
call t0 sethostname \"x\" -> ok | $in | uts0=\"x\"@user0\\
call t0 sethostname \"host\" -> ok | $in | $host
" &
  record "the host gets the name that it has" create-and-start call_1_spares_the_first "/^names/a\\
call t0 sethostname \"host\" -> ok | $in | $host
" &
  record "the file of the name is written" create-and-start call_1_spares_the_first "/^names/a\\
call t0 write_hostname_file \"host\" -> ok | $in | $host
" &
  record "the name of the child reaches the host" create-and-start call_3_same_after '/sethostname/s/uts0="host"/uts0="inside"/' &
  record "the child has the old name after the call" create-and-start call_3_same_after '/sethostname/s/uts1="inside"/uts1="host"/' &
  record "the child shares the UTS namespace" create-and-start call_2_same_after '/^task t2/s/uts1/uts0/' &
  record "the child shares the network" create-and-start call_2_same_after '/^task t2/s/net1/net0/' &
  record "the child shares the mounts" create-and-start call_2_same_after '/^task t2/s/mount1/mount0/' &
  record "the child shares the semaphores" create-and-start call_2_same_after '/^task t2/s/ipc1/ipc0/' &
  record "the child has no PID namespace of its own" create-and-start call_2_same_after '/^task t2/s/pid1/pid0/' &
  record "the maker moves too" create-and-start call_2_same_after '/clone user/s/-> user0,uts0/-> user1,uts0/' &
  record "the host owns the new UTS namespace" create-and-start call_2_same_after '/clone user/s/uts1="host"@user1/uts1="host"@user0/' &
  record "clone did not ask for a UTS namespace" create-and-start call_2_same_after 's/clone user,uts,net,/clone user,net,/' &
  record "Linux refuses what the model allows" create-and-start call_3_same_answer '/sethostname/s/-> ok/-> error 1/' &
  record "Linux allows what the model refuses" refused-rename call_2_same_answer '/sethostname/s/-> error 1/-> ok/' &
  record "a call that the model does not have" create-and-start "the model has no setns" 's/^call t2 sethostname "inside"/call t2 setns uts/' &
  record "a flag that the model does not have" create-and-start "the model has no cgroup" 's/clone user,uts,net/clone user,uts,net,cgroup/' &
  record "the record breaks off" create-and-start "the record has no end" '$d' &
  wait
} | tee all
! grep -q '^FAIL' all
