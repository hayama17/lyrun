#!/bin/bash
# Checks the model of Linux, then breaks one line at a time and expects a named proof to
# fail. LYR is the path of a built lyr. See README.md.
set -uo pipefail
cd "$(dirname "$0")"
: "${LYR:?set LYR to the path of lyr}"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

pass() { local log; log=$(mktemp "$work/XXXXXX"); "$LYR" check --dependent "$1" >"$log" 2>&1 && echo "ok    $1" || { echo "FAIL  $1"; cat "$log"; }; }
# title, file to change, sed script, file and name of the proof that must fail
refuse() {
  local d; d=$(mktemp -d "$work/XXXXXX"); cp -R .config.lyr model theorems proofs examples "$d"
  sed "$3" "$2.lyr" >"$d/$2.lyr"
  if cmp -s "$2.lyr" "$d/$2.lyr"; then echo "FAIL  $1: nothing changed"; return; fi
  if "$LYR" check --dependent "$d/$4.lyr" >"$d/log" 2>&1; then echo "FAIL  $1: accepted"; return; fi
  local line name
  line=$(sed -nE "1s|.*$4\.lyr:([0-9]+):.*error\[E3[78]\].*|\1|p" "$d/log")
  name=$([ -n "$line" ] && head -n "$line" "$d/$4.lyr" | sed -nE 's/^let (\{pub\} )?([a-z_]+).*/\2/p' | tail -1)
  if [ "$name" = "$5" ]; then echo "ok    $1: $4.$5 fails"; else echo "FAIL  $1: failed in '$name'"; cat "$d/log"; fi
}

{
  for f in $(find model theorems proofs examples -name "*.lyr"); do pass "$f" & done
  refuse "a task may refer to anything" proofs/updates 's/well_formed now -> task_within (id_used now) new ->/well_formed now -> 0 = 0 ->/' proofs/updates put_task_fits &
  refuse "a user namespace may be replaced" proofs/updates 's/(id_used now (the_user_namespace u) -> 1 ≤ 0)/(0 = 0)/' proofs/updates add_user_namespace_fits &
  refuse "a call changes the table of another task" examples/sharing '/^let {pub} first_opens :/,/^$/s/) (files 0) two_descriptors/) (files 1) two_descriptors/' examples/sharing new_descriptor_visible_in_shared_table &
  refuse "a task that ended still holds its objects" model/state 's/(task_entry_is_active (now.tasks t)) : alive now/(0 = 0) : alive now/' proofs/references living_are_in &
  refuse "a second first user namespace may be added" proofs/updates 's/only first v v_old/v_old/' proofs/updates still_one_first &
  refuse "the identity of an ended task is free again" model/updates 's/some finished/none/;s/put, some/none, put, some/' proofs/used one_keeps_used &
  refuse "task 0 does not open in time" examples/lifetime '/^let {pub} state_with_open_uts_descriptor :/,/^$/s/leading_to (ns 1)/leading_to (ns 0)/' examples/lifetime descriptor_keeps_namespace &
  refuse "a maker has no power from outside" model/capable 's/(made : creator = who.user) -> true/(made : creator = who.user) -> false/' theorems/capability made_has_reason &
  refuse "a capability counts everywhere" model/capable '/^let {pub} check_effective_or_fallback :/,/^$/s/-> otherwise) d/-> who.effective c) d/' theorems/capability here_has_reason &
  refuse "setns asks only for power over the target" model/access '/^let {pub} may_enter_namespace :/,/^$/s/sys_admin who.user_namespace_id/sys_admin (userns 1)/;s/userns_decided, uts/userns, userns_decided, uts/' theorems/access may_enter_requires_effective_sys_admin &
  refuse "a less powerful task may look" model/access '/^let {pub} may_inspect_as_peer :/,/^$/s/whom.permitted who.effective/who.effective who.effective/' examples/root_cases only_equals_are_open &
  refuse "the environment can grant" model/access '/^let {pub} may_open_task_namespace :/,/^$/s/-> and (/-> or (/' theorems/access may_open_requires_inspection_permission &
  refuse "root needs a capability for the file" model/access '/^let {pub} may_write_hostname_file :/,/^$/s/is_initial_user_root who.user/who.effective sys_admin/' examples/root_cases root_needs_no_capability_for_the_file &
  refuse "a rename leaves the name as it is" model/syscalls '/^let {pub} evaluate_hostname_write :/,/^$/s/:= new$/:= old.content/' theorems/renaming rename_writes &
  refuse "clone does not ask if the identities are unused" model/syscalls '/^let {pub} evaluate_clone_or_unshare :/,/^$/s/all_candidate_ids_are_free world now/required_if_requested false (all_candidate_ids_are_free world now)/' proofs/calls/relocate refused_or_done &
  refuse "the child shares the descriptors" model/syscalls '/^let {pub} task_after_clone_or_unshare :/,/^$/s/f.new_file_table/false/' proofs/calls/relocation with_home &
  refuse "a new user namespace is as deep as its parent" model/syscalls '/^let {pub} user_namespace_creation_operations :/,/^$/s/ + 1//' proofs/calls/relocation relocation_is_unused &
  refuse "the launch keeps the namespaces of the host" model/runtime '/^let {pub} separate :/,/^)/s/-> true/-> false/' proofs/launch/unsharing rest_is_confined &
  refuse "the launch makes no user namespace" model/runtime '/^let {pub} alone :/,/^)/s/new_user_namespace := true/new_user_namespace := false/' proofs/launch/unsharing first_gives &
  refuse "setns asks for no power over the target" model/access '/^let {pub} may_enter_namespace :/,/^$/s/has_sys_admin_on_owner now who k n/check_capability now who sys_admin who.user_namespace_id/' proofs/confinement/setns target_obeys &
  wait
} | tee "$work/all"
! grep -q '^FAIL' "$work/all"
