#!/bin/bash
# Checks the models of Linux and of the runtime, then breaks one line at a time and expects a named proof to
# fail. LYR is the path of a built lyr. See README.md.
set -uo pipefail
cd "$(dirname "$0")"
: "${LYR:?set LYR to the path of lyr}"
cpus=$(getconf _NPROCESSORS_ONLN)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

pass() { local log; log=$(mktemp "$work/XXXXXX"); "$LYR" check --dependent "$1" >"$log" 2>&1 && echo "ok    $1" || { echo "FAIL  $1"; cat "$log"; }; }
# Waits until fewer checks run than there are processors.
turn() { while [ "$(jobs -r | wc -l)" -ge "$cpus" ]; do sleep 0.05; done; }
# title, file to change, sed script, file and name of the proof that must fail
refuse() {
  local d; d=$(mktemp -d "$work/XXXXXX"); cp -R .config.lyr model theorems proofs examples runtime "$d"
  sed "$3" "$2.lyr" >"$d/$2.lyr"
  if cmp -s "$2.lyr" "$d/$2.lyr"; then echo "FAIL  $1: nothing changed"; return; fi
  if "$LYR" check --dependent "$d/$4.lyr" >"$d/log" 2>&1; then echo "FAIL  $1: accepted"; return; fi
  local line name
  line=$(sed -nE "1s|.*$4\.lyr:([0-9]+):.*error\[E3[78]\].*|\1|p" "$d/log")
  name=$([ -n "$line" ] && head -n "$line" "$d/$4.lyr" | sed -nE 's/^let (\{pub\} )?([a-z_]+).*/\2/p' | tail -1)
  if [ "$name" = "$5" ]; then echo "ok    $1: $4.$5 fails"; else echo "FAIL  $1: failed in '$name'"; cat "$d/log"; fi
}

{
  for f in $(find model theorems proofs examples runtime records -name "*.lyr"); do turn; pass "$f" & done
  turn; refuse "a task may refer to anything" proofs/updates 's/well_formed now -> task_within (id_used now) new ->/well_formed now -> 0 = 0 ->/' proofs/updates put_task_fits &
  turn; refuse "a user namespace may be replaced" proofs/updates 's/(id_used now (the_user_namespace u) -> 1 ≤ 0)/(0 = 0)/' proofs/updates add_user_namespace_fits &
  turn; refuse "a call changes the table of another task" examples/sharing '/^let {pub} first_opens :/,/^$/s/) (files 0) two_descriptors/) (files 1) two_descriptors/' examples/sharing new_descriptor_visible_in_shared_table &
  turn; refuse "a task that ended still holds its objects" model/state 's/(task_entry_is_active (now.tasks t)) :$/(0 = 0) :/' proofs/references living_are_in &
  turn; refuse "a second first user namespace may be added" proofs/updates 's/only first v v_old/v_old/' proofs/updates still_one_first &
  turn; refuse "the identity of an ended task is free again" model/updates 's/some finished/none/' proofs/used one_keeps_used &
  turn; refuse "task 0 does not open in time" examples/lifetime '/^let {pub} state_with_open_uts_descriptor :/,/^$/s/leading_to (ns 1)/leading_to (ns 0)/' examples/lifetime descriptor_keeps_namespace &
  turn; refuse "a maker has no power from outside" model/capable 's/| _ _ _ (yes _) (yes _) -> true/| _ _ otherwise (yes _) (yes _) -> otherwise/' theorems/capability made_has_reason &
  turn; refuse "a capability counts everywhere" model/capable '/^let {pub} check_effective_or_fallback :/,/^$/s/| _ _ otherwise (no _) -> otherwise/| who c _ (no _) -> who.effective c/' theorems/capability here_has_reason &
  turn; refuse "setns asks only for power over the target" model/access '/^let {pub} may_enter_namespace :/,/^$/s/sys_admin who.user_namespace_id/sys_admin (userns 1)/;s/userns_decided, uts/userns, userns_decided, uts/' theorems/access may_enter_requires_effective_sys_admin &
  turn; refuse "a less powerful task may look" model/access '/^let {pub} may_inspect_as_peer :/,/^$/s/whom.permitted who.effective/who.effective who.effective/' examples/root_cases only_equals_are_open &
  turn; refuse "the environment can grant" model/access '/^let {pub} may_open_task_namespace :/,/^$/s/-> and (/-> or (/' theorems/access may_open_requires_inspection_permission &
  turn; refuse "root needs a capability for the file" model/access '/^let {pub} may_write_hostname_file :/,/^$/s/is_initial_user_root who.user/who.effective sys_admin/' examples/root_cases root_needs_no_capability_for_the_file &
  turn; refuse "a rename leaves the name as it is" model/syscalls '/^let {pub} evaluate_hostname_write :/,/^$/s/:= new,$/:= old.content,/' theorems/renaming rename_writes &
  turn; refuse "clone does not ask if the identities are unused" model/syscalls '/^let {pub} evaluate_clone_or_unshare :/,/^$/s/all_candidate_ids_are_free world now/required_if_requested false (all_candidate_ids_are_free world now)/' proofs/calls/relocate refused_or_done &
  turn; refuse "opening does not ask if the file is unused" model/syscalls '/^let {pub} evaluate_open :/,/^$/s/all_candidate_ids_are_free world now/true/;s/bool.(bool)/bool.(bool, true)/' proofs/calls/open_namespace open_is_sound &
  turn; refuse "the child shares the descriptors" model/syscalls '/^let {pub} task_after_clone_or_unshare :/,/^$/s/f.new_file_table/false/' proofs/calls/relocation with_home &
  turn; refuse "a new user namespace is as deep as its parent" model/syscalls '/^let {pub} user_namespace_creation_operations :/,/^$/s/ + 1//' proofs/calls/relocation relocation_is_unused &
  turn; refuse "the launch keeps the namespaces of the host" model/runtime '/^let {pub} separate :/,/^)/s/-> true/-> false/' proofs/launch/unsharing rest_is_confined &
  turn; refuse "the launch makes no user namespace" model/runtime '/^let {pub} alone :/,/^)/s/new_user_namespace := true/new_user_namespace := false/' proofs/launch/unsharing first_gives &
  turn; refuse "setns asks for no power over the target" model/access '/^let {pub} may_enter_namespace :/,/^$/s/has_sys_admin_on_owner now who k n/check_capability now who sys_admin who.user_namespace_id/' proofs/confinement/setns target_obeys &
  turn; refuse "a message is heard that nobody sent" runtime/together '/hears (role_of w) m.0 f = true -> now.sent f = true/s/now.sent f = true/0 = 0/' runtime/proofs/given given &
  turn; refuse "a process tells what it does not know" runtime/program '/^let {pub} tells :/,/^$/s/child_confined/it_is_mapped/' runtime/acting told_is_given &
  turn; refuse "two starts claim one permit" runtime/permit 's/(a = on_shelf, b = held w)/(a = a, b = held w)/' runtime/permit not_from_others &
  turn; refuse "running keeps the permit" runtime/program 's/| run          -> uses/| run          -> keeps/' runtime/container told &
  turn; refuse "a name is written by anybody" runtime/program '/^let {pub} needs :/,/^$/s/only (same_role me) nobody (same_role me) true/only nobody nobody (same_role me) true/' runtime/container told &
  turn; refuse "a name is written without a look" runtime/program '/^let {pub} needs :/,/^$/s/only (same_role me) nobody (same_role me) true/only (same_role me) nobody nobody true/' runtime/container told &
  turn; refuse "the child skips the look" runtime/hostname 's/step check_name give_up (step set_name give_up rest)/step set_name give_up rest/' runtime/hostname child_verifies &
  turn; refuse "create looks for the child" runtime/program '/^let {pub} child_is_checked :/,/^$/s/| _     -> nothing/| _     -> only nobody nobody (same_role child) false false false false false/' runtime/acting look_vouches &
  turn; refuse "a look finds what it likes" runtime/tasks '/^let {pub} checks_name :/,/^$/s/a.task_of w = some t/0 = 0/' runtime/kernel_as_machine a_kernel_fits &
  turn; refuse "the owner is not asked for" runtime/decisions/rename 's/(same owner own)/(not below)/' runtime/decisions/look yes_owns &
  turn; refuse "nobody asks where the maker is" runtime/decisions/three_looks 's/shown  : parent_is_shown b own maker -> below = true/shown  : 0 = 0/' runtime/decisions/lasting a_yes_gives_it &
  turn; refuse "a place is not known again" runtime/decisions/look 's/itself   : ∀ (u : user_namespace_id) -> same (name u) (name u) = true/itself   : 0 = 0/' runtime/decisions/look yes_sets_apart &
  turn; refuse "another task writes the name" runtime/tasks '/^let {pub} writes_name :/,/^$/s/a.task_of w = some t/0 = 0/' runtime/always_safe always_safe &
  turn; refuse "spawn makes no user namespace" runtime/linux/starts 's/new_user_namespace := true/new_user_namespace := false/;s/bool.(bool, true)/bool.(bool, false, true)/' runtime/linux/spawn fits &
  turn; refuse "the child is ready in the root of the host" runtime/programs 's/do switch_root give_up (/do hear_mapped give_up (/' runtime/hostname child_verifies &
  turn; refuse "ready needs no switch" runtime/program '/^let {pub} needs :/,/^$/s/| _ say_ready    -> it_is_switched/| _ say_ready    -> it_is_mapped/' runtime/proofs/switches_first not_yet &
  turn; refuse "the child writes its name first" runtime/programs 's/hear_born give_up (/set_name give_up (/' runtime/hostname child_verifies &
  turn; refuse "a map of users may be written again" model/syscalls '/^let {pub} write_uid_map_of :/,/^$/s/slot_is_empty (now.uid_maps u)/may_adjust_uid_map now who u/' examples/uid_maps the_second_write_fails &
  turn; refuse "two users need no power outside" model/access '/^let is_only_user :/,/^$/s/decision_to_bool (nat_decided line.count 1)/true/' examples/uid_maps two_users_are_refused &
  turn; refuse "leaving root keeps the capabilities" model/privileges '/^let {pub} permitted_after_setresuid :/,/^$/s/held false/held held/' examples/setresuid leaving_root_drops_them &
  turn; refuse "anybody may become root" model/access '/^let {pub} may_take_user :/,/^$/s/is_same_user who.saved_user new/is_same_user new new/' examples/setresuid without_power_there_is_no_way_back &
  turn; refuse "no_new_privs does not hold execve back" model/execve '/^let {pub} is_downgraded :/,/^$/s/or o.no_new_privs (world.unsafe_to_gain_in_execve t)/world.unsafe_to_gain_in_execve t/' theorems/execve no_new_capability &
  turn; refuse "the ambient set need not be permitted" model/execve '/^let {pub} may_execve :/,/^$/s/and (o.credential.permitted c)/and true/' theorems/execve no_new_capability &
  turn; refuse "the look before execve forgets no_new_privs" theorems/ready 's/bound : o.no_new_privs = true/bound : 0 = 0/' theorems/execve a_program_stays_in_the_limit &
  turn; refuse "a call does what it likes" runtime/linux/calls '/^let {pub} makes_call :/,/^$/s/call_transition t c o a.now b.now/0 = 0/' runtime/linux/each_goes_on callers_go_on &
  turn; refuse "an instruction that breaks off does what it likes" runtime/call_by_call '/^let {pub} breaks_off :/,/^$/s/makes w c (failed why) a b/0 = 0/' runtime/proofs/calls_are_a_run broken_off &
  turn; refuse "a killed process does what it likes" runtime/linux/calls '/^let {pub} ends_now :/,/^$/s/call_transition t exit success a.now b.now/0 = 0/' runtime/linux/each_goes_on the_dying_go_on &
  turn; refuse "the look is from another run" runtime/linux/looked_back '/^let {pub} looked_back :/,/^$/s/reachable start before/0 = 0/' runtime/linux/law_looking_back linux_looks_back &
  turn; refuse "lock_down leaves a user its capabilities" runtime/linux/calls '/^let {pub} no_more_than :/,/^$/s/permitted   := limit/permitted   := | (c : capability) -> true/' runtime/linux/no_power no_more_is_left &
  turn; refuse "nobody asks who is meant outside" runtime/decisions/users 's/(same outside_now outside)/(same count_now count)/' runtime/decisions/asked_users yes_is_right &
  turn; refuse "one right number is enough" runtime/decisions/users 's/both (same inside_now inside)/both (same count_now count)/' runtime/decisions/asked_users yes_is_right &
  turn; refuse "what the file shows is not the map" runtime/decisions/asked_users 's/same  : now.uid_maps u = uid_map_in_the_kernel now u lines/same  : 0 = 0/' runtime/decisions/asked_users a_yes_lasts &
  turn; refuse "the child becomes a user without a look at its map" runtime/programs 's/do hear_mapped give_up (/do hear_born give_up (/' runtime/hostname child_verifies &
  turn; refuse "the program runs without no_new_privs" runtime/decisions/run 's/both bound (fits held limit)/both (fits held limit) (fits held limit)/' runtime/decisions/limited_run ready_is_yes &
  turn; refuse "three files are four" runtime/decisions/open_files 's/no_more_than 2 (fd_number d)/no_more_than 3 (fd_number d)/' runtime/decisions/open_files this_one_is_closed &
  turn; refuse "a mark leaves out the first one" runtime/decisions/open_files 's/with_close_on_exec_from 3/with_close_on_exec_from 4/' runtime/decisions/open_files marked &
  turn; refuse "the program runs without the mark" runtime/linux/calls 's/then_call (as_it_is (close_on_exec_from 3), just_execve)/just_execve/' runtime/linux/mark_gate run_is_longer &
  turn; refuse "the child opens a file after the mark" runtime/linux/calls 's/then_call (as_it_is (close_on_exec_from 3), just_execve)/then_call (as_it_is (close_on_exec_from 3), opens false just_execve)/' runtime/linux/mark_gate the_mark_gives_it &
  turn; refuse "the mark leaves the table to the others" model/syscalls '/^let {pub} with_file_table :/,/^$/s/file_table   := f/file_table   := o.file_table/' proofs/calls/marking marking_is_sound &
  turn; refuse "another process is the same task" runtime/tasks 's/task_of w = some t -> v = w/task_of w = some t -> 0 = 0/' runtime/linux/its_own_files not_the_child &
  turn; refuse "nobody asks for the limit" runtime/decisions/run 's/both bound (fits held limit)/both bound bound/' runtime/decisions/limited_run ready_is_yes &
  turn; refuse "the child shares the namespaces of the host" runtime/linux/starts 's/new_namespace      := separate/new_namespace      := | (k : namespace_kind) -> false/;s/bool.(bool, true)/bool.(bool, false, true)/' runtime/linux/spawn fits &
  turn; refuse "the program runs without the last question" runtime/linux/calls 's/after_a_yes (asked := may_i_run, next := execve)/as_it_is execve/' runtime/linux/asks_to_run asked_first &
  turn; refuse "the child becomes another user than the asked one" runtime/linux/calls 's/setresuid wanted.uid/setresuid 0/' runtime/linux/calls_stay locking_down_stays &
  turn; refuse "the child goes on without a look at the numbers" runtime/linux/calls 's/after_a_yes (asked := are_my_users_right, next := open_other false)/as_it_is (open_other false)/' runtime/linux/users_gate hear_mapped_has_the_gate &
  turn; refuse "the task itself goes on after its look" proofs/calls/other_tasks '/^let {pub} by_another :/,/^$/s/other : x = t -> 1 ≤ 0/other : 0 = 0/' proofs/calls/other_tasks another_call_keeps &
  turn; bash records/check.sh &
  wait
} | tee "$work/all"
! grep -q '^FAIL' "$work/all"
