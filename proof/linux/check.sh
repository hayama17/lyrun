#!/bin/bash
# Checks the model of Linux, then breaks one line at a time and expects a named proof to
# fail. LYR is the path of a built lyr. See README.md.
set -uo pipefail
cd "$(dirname "$0")"
: "${LYR:?set LYR to the path of lyr}"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

pass() { "$LYR" check --dependent "$1.lyr" >"$work/$1.log" 2>&1 && echo "ok    $1" || { echo "FAIL  $1"; cat "$work/$1.log"; }; }
# title, file to change, sed script, file and name of the proof that must fail
refuse() {
  local d; d=$(mktemp -d "$work/XXXXXX"); cp ./*.lyr "$d"
  sed "$3" "$2.lyr" >"$d/$2.lyr"
  if cmp -s "$2.lyr" "$d/$2.lyr"; then echo "FAIL  $1: nothing changed"; return; fi
  if "$LYR" check --dependent "$d/$4.lyr" >"$d/log" 2>&1; then echo "FAIL  $1: accepted"; return; fi
  local line name
  line=$(sed -nE "1s/.*\/$4\.lyr:([0-9]+):.*error\[E3[78]\].*/\1/p" "$d/log")
  name=$([ -n "$line" ] && head -n "$line" "$d/$4.lyr" | sed -nE 's/^let (\{pub\} )?([a-z_]+).*/\2/p' | tail -1)
  if [ "$name" = "$5" ]; then echo "ok    $1: $4.$5 fails"; else echo "FAIL  $1: failed in '$name'"; cat "$d/log"; fi
}

{
  for f in *.lyr; do pass "${f%.lyr}" & done
  refuse "a task may refer to anything" updates 's/well_formed now -> task_within (present now) new ->/well_formed now -> 0 = 0 ->/' updates put_task_fits &
  refuse "a user namespace may be replaced" updates 's/(present now (the_user_namespace u) -> 1 ≤ 0)/(0 = 0)/' updates add_user_namespace_fits &
  refuse "a call changes the table of another task" example '/^let {pub} first_opens :/,/^$/s/) (files 0) two_descriptors/) (files 1) two_descriptors/' example shared_table_shows_it &
  refuse "a task that ended still holds its objects" state 's/(is_active (now.tasks t)) : alive now/(0 = 0) : alive now/' well_formed living_are_in &
  refuse "a second first user namespace may be added" updates 's/only first v v_old/v_old/' updates still_one_first &
  refuse "the identity of an ended task is free again" updates 's/some finished/none/' example ended_is_not_unused &
  refuse "task 0 does not open in time" example '/^let {pub} opened :/,/^$/s/leading_to (ns 1)/leading_to (ns 0)/' example descriptor_keeps_namespace &
  refuse "a maker has no power from outside" capable 's/o.creator = who.user/o.creator = o.creator/' capable made_has_reason &
  refuse "a capability counts everywhere" capable '/^let here_or :/,/^$/s/-> otherwise) d/-> who.effective c) d/' capable here_has_reason &
  refuse "setns asks only for power over the target" access '/^let {pub} may_enter_namespace :/,/^$/s/sys_admin who.within/sys_admin (userns 1)/;s/userns_decided, uts/userns, userns_decided, uts/' access entering_needs_power_at_home &
  refuse "a less powerful task may look" access '/^let {pub} may_inspect_as_peer :/,/^$/s/whom.permitted who.effective/who.effective who.effective/' root_cases only_equals_are_open &
  refuse "the environment can grant" access '/^let {pub} may_open_namespaces :/,/^$/s/-> and (/-> or (/' access opening_needs_power &
  refuse "root needs a capability for the file" access '/^let {pub} may_write_hostname_file :/,/^$/s/is_root who.user/who.effective sys_admin/' root_cases root_needs_no_capability_for_the_file &
  wait
} | tee "$work/all"
! grep -q '^FAIL' "$work/all"
