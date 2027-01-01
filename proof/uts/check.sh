#!/bin/bash
# Checks the UTS proofs, then breaks one line at a time and expects a named proof to fail.
# LYR is the path of a built lyr. See README.md.
set -uo pipefail
cd "$(dirname "$0")"
: "${LYR:?set LYR to the path of lyr}"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

pass() { "$LYR" check --dependent "$1.lyr" >"$work/$1.log" 2>&1 && echo "ok    $1" || { echo "FAIL  $1"; cat "$work/$1.log"; }; }
# title, file to change, sed script, proof that must fail, name of the claim in it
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
  for f in *.lyr; do f=${f%.lyr}; pass $f & done
  refuse "first call is sethostname" model 's/-> unshare_uts now child fresh/-> set_hostname now child requested/' launch every_event &
  refuse "failure is ignored" model 's/(then (unchanged next false now, end))/(then (unchanged next false now, rest now))/' launch every_event &
  refuse "launch always fails" model 's/when_true (fails out next)/when_true true/' launch launch_can_hand_off &
  refuse "write is not recorded" model 's/:= written_by before caller c/:= nothing/' launch write_is_recorded &
  refuse "new number may be in use" launch 's/: before.namespaces fresh = unused/: 0 = 0/' launch fresh_is_new &
  refuse "setns asks for no power over the target" linux 's/over_target : has_power_over now who n/over_target : 0 = 0/' power entering_stays_powerless &
  refuse "setns asks for no power at home" linux 's/at_home     : has_power_at_home now who/at_home     : 0 = 0/' rename opened &
  refuse "any task can be looked into" linux 's/now.may_open who m.target = true/0 = 0/' reach unreachable_lasts &
  refuse "dropping keeps the capability" linux 's/within := who.within, sys_admin := false/within := who.within, sys_admin := who.sys_admin/' power dropping_adds_no_power &
  refuse "a new user namespace gives power over the first one" linux 's/user := who.user, within := u, sys_admin := true/user := who.user, within := userns 0, sys_admin := true/' power new_user_stays_sound &
  refuse "the sysctl write is not recorded" linux '/^let {pub} written_by/,/^$/s/^      | (new : hostname) -> wrote (now.namespace_of who)$/      | (new : hostname) -> nothing/' linux after_any_call &
  wait
} | tee "$work/all"
! grep -q '^FAIL' "$work/all"
