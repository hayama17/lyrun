# Writes the calls of a record of observe.c as events of record.lyr, and after each one what
# has to hold for it. What does not fit the model at all is an error here.
function bad(why) { print FILENAME ":" FNR ": " why >"/dev/stderr"; failed = 1; exit 1 }
function number(text) { return substr(text, match(text, /[0-9]+$/)) + 0 }
function yes(is) { return is ? "true" : "false" }
function has(list, word) { return index("," list ",", "," word ",") > 0 }
function grow(kind, n) { if (n >= next_one[kind]) next_one[kind] = n + 1 }
function place(text,    p, i, s) { # user0,uts0,net0,mount0,ipc0,pid0
  if (split(text, p, ",") != 6) bad("no place: " text)
  for (i = 1; i <= 6; i++) {
    grow(word[i], number(p[i]))
    s = s (i > 1 ? ", " : "") field[i] " := " (i > 1 ? "ns " : "userns ") number(p[i])
  }
  return "some (" s ")"
}
function task(t, at, more) { return "task_in (t := task " t ", at := " at ", more := " more ")" }
function names(from,    i, p, s) { # uts0=#0@user0 ...
  s = "no_more"
  for (i = NF; i >= from; i--) {
    if (split($i, p, /@|=#/) != 3) bad("no name: " $i)
    grow("uts", number(p[1]))
    s = "name_of (n := ns " number(p[1]) ", is := some (owner_user_namespace_id := userns " number(p[3]) ", content := name " p[2] "), more := " s ")"
  }
  return s
}

# Only whether two names are the same matters, so each one gets a number.
{
  if ($3 == "write_hostname_file") sub(/\\x0a"/, "\"") # the kernel drops it
  while (match($0, /"[^"]*"/)) {
    text = substr($0, RSTART, RLENGTH)
    if (!(text in known)) known[text] = count++
    $0 = substr($0, 1, RSTART - 1) "#" known[text] substr($0, RSTART + RLENGTH)
  }
}
# A task can be seen after the call that made it, so the file is read twice.
NR == FNR { if ($1 == "task") born[$2] = $3; last = $1; next }
FNR == 1 && last != "others" { bad("the record has no end") }
$1 == "names" && !calls {
  print "let first_sight := " task(0, place(born["t0"]), names(2))
  print "let first_agrees : seen booted first_sight = first_sight := opaque refl"
  print "let now_1 := booted"
  next_one["task"] = 1
}
# call t0 clone user,uts,net -> t1 | BEFORE -> AFTER | NAMES, and "error 1" for a failure
$1 == "call" {
  i = ++calls; by = number($2); error = $6 == "error"; at = 8 + error
  if ($3 == "sethostname" || $3 == "write_hostname_file") {
    if ($4 !~ /^#/) bad("the new name was not read")
    call = $3 " (name " substr($4, 2) ")"
  } else if ($3 == "clone" || $3 == "unshare") {
    n = split($4, f, ",")
    for (k = 1; k <= n; k++) if (f[k] !~ /^(user|uts|net|mount|ipc|pid|files|-)$/) bad("the model has no " f[k])
    call = $3 " (flags " yes(has($4, "user")) " (for_kinds"
    for (k = 2; k <= 6; k++) call = call " " yes(has($4, word[k]))
    call = call ") " yes(has($4, "files") == ($3 == "unshare")) ")"
  } else bad("the model has no " $3)
  if ($(at - 1) != "|" || $(at + 1) != "->" || $(at + 3) != "|") bad("no call")
  new = "world " yes(!error) " " next_one["task"] " " next_one["user"] " (for_kinds {a := nat}"
  for (k = 2; k <= 6; k++) new = new " " next_one[word[k]]
  new = new ") " i
  before = task(by, place($at), "no_more")
  after = names(at + 4)
  if ($3 == "clone" && !error) {
    if (!($6 in born)) bad($6 " was never seen")
    after = task(number($6), place(born[$6]), after); grow("task", number($6))
  }
  after = task(by, place($(at + 2)), after)
  print "let call_" i " : event := (by := task " by ", call := " call ", world := " new ", done := " yes(!error) ", before := " before ", after := " after ")"
  for (k = split("same_before same_answer same_after", f, " "); k; k--)
    print "let call_" i "_" f[k] " : " f[k] " now_" i " call_" i " := opaque refl"
  print "let call_" i "_spares_the_first : spares_the_first now_" i " call_" i " = true := opaque refl"
  print "let now_" i + 1 " := later now_" i " call_" i
}
BEGIN {
  # pid is the namespace for the children, as /proc/PID/ns/pid_for_children has it.
  split("user uts net mount ipc pid", word, " ")
  split("user uts network mount ipc pid_for_children", field, " ")
  print "let env.core.(bool.(false, true), num.(nat), proof.(refl))"
  print "let env.package.(examples.booted.(booted), model.objects.(name, ns, task, userns), model.syscalls.(clone, sethostname, unshare, write_hostname_file), model.table.(some), records.record.(event, flags, for_kinds, later, name_of, no_more, same_after, same_answer, same_before, seen, spares_the_first, task_in, world))"
}
END { if (!failed && !calls) { print "no calls" >"/dev/stderr"; exit 1 } }
