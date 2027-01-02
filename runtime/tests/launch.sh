#!/bin/sh
# launch.sh LYRUN, as root in a machine that may be broken: create and start for real.
lyrun=$1
work=$(mktemp -d); cd "$work" || exit 1
hostname host

bundle() { # args, hostname member, namespaces, cwd, size of the map, uid, its number outside, capabilities
  mkdir -p "b$n"
  cat >"b$n/config.json" <<END
{"ociVersion":"1.2.1","root":{"path":"${root-/}"},${2-\"hostname\":\"inside\",}
 "process":{"cwd":"${4-/}","noNewPrivileges":true,$8"args":$1,"env":["A=yes"],"user":{"uid":${6-0},"gid":0}},
 "linux":{"namespaces":[{"type":"user"}${3-,{\"type\":\"uts\"\}}],
  "uidMappings":[{"containerID":${6-0},"hostID":${7-1000},"size":${5-10}}],"gidMappings":[{"containerID":0,"hostID":1000,"size":10}]}}
END
}
create() { timeout 9 "$lyrun" create "c$n" "b$n" 2>&1; echo "create $?"; }
start() { timeout 9 "$lyrun" start "c$n" 2>&1; echo "start $?"; }
left() { # what is still there of a container
  [ -e "/run/lyrun/c$n" ] && echo "directory left"
  ps -o args | grep -q "^$lyrun create c$n " && echo "process left"
  echo "host is $(hostname)"
}
n=0
check() { # title, what was wanted; what was found comes in
  found=$(cat)
  if [ "$found" = "$2" ]; then echo "ok   $1"; else echo "FAIL $1"; echo "$found" | sed 's/^/     /'; fi
}
next() { n=$((n + 1)); }

next; bundle "[\"/bin/sh\",\"-c\",\"echo \$(hostname) \$(id -u) \$A >$work/out\"]"; chmod 777 "$work"
{ create; cat out 2>&1 | sed 's/.*No such.*/not run yet/'; start; sleep 1; cat out; hostname; start; create; } |
  check "create waits, one start runs, and the host keeps its name" "create 0
not run yet
start 0
inside 0 yes
host
lyrun: start: find_child: error 6 of Linux
start 1
lyrun: create: there is a container with this ID
create 1"

next; bundle '["/bin/true"]' ''
{ create; start; left | grep host; } | check "no name asked for" "create 0
start 0
host is host"

# The container may mount, and the host sees nothing of it. Its first program is the process 1.
next; bundle "[\"/bin/sh\",\"-c\",\"{ echo \$\$; mount -t tmpfs none /mnt && echo mounted; for k in mnt ipc pid net uts; do readlink /proc/self/ns/\$k; done; } >$work/own 2>&1\"]" \
  '' ',{"type":"uts"},{"type":"network"},{"type":"mount"},{"type":"ipc"},{"type":"pid"}' / 10 0 1000 \
  '"capabilities":{"bounding":["CAP_SYS_ADMIN"],"effective":["CAP_SYS_ADMIN"],"permitted":["CAP_SYS_ADMIN"]},'
{ create; start; sleep 1; head -2 own; grep -c : own; for k in mnt ipc pid net uts; do readlink /proc/self/ns/$k; done | sort - own | uniq -d
  mount | grep -c ' /mnt '; } | check "a container has its own of every kind" "create 0
start 0
1
mounted
5
0"

# A root of its own. Nothing of the host is there but the six devices. The link would lead a
# mount to the host, were it looked up before the switch.
next; mkdir -p "b$n/rootfs/inner" "b$n/rootfs/tmp" /inner; cp -a /bin /lib "b$n/rootfs"; ln -s /inner "b$n/rootfs/proc"
chown -hR 1000:1000 "b$n/rootfs"; touch /outside
root=rootfs bundle '["/bin/sh","-c","exec >/tmp/out 2>&1; b=/bin/busybox; echo $$; ls /; ls /proc | grep -c ^[0-9]; $b cut -d\" \" -f5 /proc/self/mountinfo | $b sort; echo x >/dev/null && $b head -c 3 /dev/urandom | $b wc -c; mount -t tmpfs x /tmp || echo refused; pwd"]' \
  '' ',{"type":"uts"},{"type":"network"},{"type":"mount"},{"type":"ipc"},{"type":"pid"}'
{ create; start; sleep 1; cat "b$n/rootfs/tmp/out"; ls /inner | wc -l; mount | grep -c "$work/b$n"; } |
  check "a container has only the files of its root" "create 0
start 0
1
bin
dev
inner
lib
proc
tmp
3
/
/dev
/dev/full
/dev/null
/dev/random
/dev/tty
/dev/urandom
/dev/zero
/inner
3
mount: permission denied (are you root?)
refused
/
0
0"

# Linux refuses a new /sys too while parts of this one are hidden.
awk '$5 ~ "^/sys/" && $5 != "/sys/fs/cgroup" { print $5 }' /proc/self/mountinfo | sort -r | while read -r m; do umount "$m"; done
# What ctr asks for. A wish for a mount of the host would be refused, see config.lyr.
next; mkdir -p "b$n/rootfs/tmp" "b$n/rootfs/etc/ro" "b$n/rootfs/etc/dir/inner"; cp -a /bin /lib "b$n/rootfs"; echo secret >"b$n/rootfs/etc/hidden"; echo open >"b$n/rootfs/etc/ro/file"
chown -hR 1000:1000 "b$n/rootfs"
cat >"b$n/rootfs/look" <<'END'
exec >>/tmp/out 2>&1; b=/bin/busybox
$b awk '$5 != "/" && $5 !~ "^/dev/(null|zero|full|random|urandom|tty)$" { print $5, $6 }' /proc/self/mountinfo | $b sed 's/,relatime//' | $b sort
echo "hidden: $(cat /etc/hidden) $($b wc -c </proc/timer_list) $(ls /etc/dir)"
(echo x >/etc/ro/file) 2>/dev/null || echo "no write"; cat /etc/ro/file
(echo x >/proc/sys/kernel/hostname) 2>/dev/null || echo "no write"
: </dev/ptmx && echo "a terminal"; echo "by its link" >>/dev/fd/1; echo x >/dev/shm/x && echo "shared memory"
END
root=rootfs bundle '["/bin/sh","/look"]' '"mounts":[{"destination":"/proc","type":"proc","options":["nosuid","noexec","nodev"]},{"destination":"/dev","type":"tmpfs","options":["nosuid","strictatime","mode=755","size=65536k"]},{"destination":"/dev/pts","type":"devpts","options":["nosuid","noexec","newinstance","ptmxmode=0666","mode=0620","gid=5"]},{"destination":"/dev/shm","type":"tmpfs","options":["nosuid","noexec","nodev","mode=1777","size=65536k"]},{"destination":"/dev/mqueue","type":"mqueue","options":["nosuid","noexec","nodev"]},{"destination":"/sys","type":"sysfs","options":["nosuid","noexec","nodev","ro"]},{"destination":"/run","type":"tmpfs","options":["nosuid","strictatime","mode=755","size=65536k"]}],' \
  ',{"type":"network"},{"type":"mount"},{"type":"ipc"},{"type":"pid"}],"maskedPaths":["/etc/hidden","/proc/timer_list","/etc/dir","/not/there"],"readonlyPaths":["/proc/sys","/etc/ro","/not/there"'
{ create; start; sleep 1; cat "b$n/rootfs/tmp/out"; } | check "the mounts that ctr asks for" "create 0
start 0
/dev rw,nosuid
/dev/mqueue rw,nosuid,nodev,noexec
/dev/pts rw,nosuid,noexec
/dev/shm rw,nosuid,nodev,noexec
/etc/dir ro,nosuid,nodev,noexec
/etc/hidden rw,nosuid
/etc/ro ro,nodev
/proc rw,nosuid,nodev,noexec
/proc/sys ro,nosuid,nodev,noexec
/proc/timer_list rw,nosuid
/run rw,nosuid
/sys ro,nosuid,nodev,noexec
hidden:  0 
no write
open
no write
a terminal
by its link
shared memory"

# No cgroup hands a controller down while a process is in it.
mkdir -p /sys/fs/cgroup/init; while read -r p; do echo "$p" >/sys/fs/cgroup/init/cgroup.procs; done </sys/fs/cgroup/cgroup.procs 2>/dev/null
limited() { bundle '["/bin/sleep","94"]' '' ',{"type":"uts"}],"cgroupsPath":"'"$1"'","resources":{'"$2"'},"x":[{}'; }
cg=/sys/fs/cgroup/some/where
next; limited /some/where '"memory":{"limit":50000000,"swap":60000000,"reservation":4096},"cpu":{"shares":2048,"quota":50000,"period":100000,"cpus":"0"},"pids":{"limit":7},"hugepageLimits":[{"pageSize":"2MB","limit":4194304}],"unified":{"memory.high":"40001536"}'
{ create; for f in memory.max memory.swap.max memory.low memory.high cpu.weight cpu.max cpuset.cpus pids.max hugetlb.2MB.rsvd.max; do echo "$f $(cat $cg/$f)"; done
  read -r pid _ <"/run/lyrun/c$n/process"; grep -cx "$pid" $cg/cgroup.procs
  first=$n; n=x; limited /some/where ''; create; n=$first
  start; timeout 20 "$lyrun" delete --force "c$n"; ls -d $cg 2>&1; left; } |
  check "the limits of the config" "create 0
memory.max 49999872
memory.swap.max 9998336
memory.low 4096
memory.high 40001536
cpu.weight 174
cpu.max 50000 100000
cpuset.cpus 0
pids.max 7
hugetlb.2MB.rsvd.max 4194304
1
lyrun: create: the cgroup has processes in it, or it is frozen
create 1
start 0
ls: $cg: No such file or directory
host is host"

next; limited /some/where '"unified":{"memory.none":"1"}'
{ create; ls -d $cg 2>&1; left; } | check "a limit that Linux does not have" "lyrun: create: Linux does not take memory.none for the cgroup
create 1
ls: $cg: No such file or directory
host is host"

# One that was there before stays.
next; mkdir -p $cg; limited some/where '"pids":{"limit":0}'
{ create; cat $cg/pids.max; timeout 20 "$lyrun" delete --force "c$n"; ls -d $cg; rmdir $cg; } |
  check "a cgroup of somebody else" "create 0
0
$cg"

# The PIDs are those of the host, so only the cgroup knows the second process.
next; bundle '["/bin/sh","-c","sleep 93 & exit"]'
{ create; start; sleep 1; ps -o args | grep -o 'sleep 93$'; "$lyrun" delete "c$n"; echo "delete $?"; ps -o args | grep -o 'sleep 93$'; left; } |
  check "delete ends what the container left behind" "create 0
start 0
sleep 93
delete 0
host is host"

# The hard limit goes above that of the caller, which the container could not do for itself.
next; bundle "[\"/bin/sh\",\"-c\",\"{ grep ^Groups /proc/self/status; ulimit -n; ulimit -Hn; ulimit -c; } >$work/gets 2>&1\"]"
sed -i 's/"gid":0}/"gid":0,"additionalGids":[3,7]},"rlimits":[{"type":"RLIMIT_NOFILE","soft":50,"hard":5000},{"type":"RLIMIT_CORE","soft":18446744073709551615,"hard":18446744073709551615}]/' "b$n/config.json"
{ (ulimit -n 1000; ulimit -c 0; create); start; sleep 1; tr '\t' ' ' <gets; } | check "the groups and the rlimits" "create 0
start 0
Groups: 3 7 
50
5000
unlimited"

# The first has no program of this name, only a directory and a file that is none.
next; mkdir -p p1/look p2; echo no >p2/look; mkdir p3; printf '#!/bin/sh\necho "$0 $*" >%s/looked\n' "$work" >p3/look; chmod 755 p3 p3/look
bundle '["look","x"]'; sed -i "s|\"A=yes\"|\"A=yes\",\"PATH=$work/none:$work/p1:$work/p2:$work/p3\"|" "b$n/config.json"
{ create; start; sleep 1; sed "s|$work||" looked; } | check "a program from the PATH of the container" "create 0
start 0
/p3/look x"
next; bundle '["true"]'; { create; start; } | check "a program without any PATH" "create 0
start 0"
next; bundle '["none"]'; { create; start; } | check "a program that no PATH has" "create 0
lyrun: child: run: error 2 of Linux
lyrun: start: hear_run: error 2 of Linux
start 1"

# The map has ten numbers.
next; bundle '["/bin/true"]'; sed -i 's/"gid":0}/"gid":0,"additionalGids":[10]}/' "b$n/config.json"
{ create; start; } | check "a group that the container has not" "create 0
lyrun: child: lock_down: error 22 of Linux
lyrun: start: hear_run: the other process ended before it answered
start 1"

# An image can bring a device. Linux lets everybody open it, were it not for the mount.
next; mkdir -p "b$n/rootfs/tmp"; cp -a /bin /lib "b$n/rootfs"; chown -hR 1000:1000 "b$n/rootfs"; mknod -m 666 "b$n/rootfs/brought" c 1 5
root=rootfs bundle '["/bin/sh","-c","exec >/tmp/out 2>&1; (: </brought) || echo closed; (: </dev/zero) && echo open"]' '' ',{"type":"mount"},{"type":"pid"}],"resources":{"devices":[{"allow":false,"access":"rwm"},{"allow":true,"type":"c","major":1,"minor":5,"access":"rw"}]},"x":[{}'
{ create; start; sleep 1; cat "b$n/rootfs/tmp/out"; } | check "no device of the image" "create 0
start 0
/bin/sh: can't open /brought: Permission denied
closed
open"

next; root=none bundle '["/bin/true"]' '' ',{"type":"mount"},{"type":"pid"}'
{ create; left; } | check "no such root" "lyrun: child: switch_root: error 2 of Linux
lyrun: create: hear_ready: the other process ended before it answered
create 1
host is host"

# CAP_KILL and CAP_BPF, which are the bits 5 and 39.
next; two='["CAP_KILL","CAP_BPF"]'
bundle "[\"/bin/sh\",\"-c\",\"grep -E '^(Cap|NoNew)' /proc/self/status >$work/caps\"]" '' '' / 10 0 1000 \
  "\"capabilities\":{\"bounding\":$two,\"effective\":$two,\"permitted\":$two},"
{ create; start; sleep 1; tr -s '\t' ' ' <caps; } | check "root has the two capabilities of the config" "create 0
start 0
CapInh: 0000000000000000
CapPrm: 0000008000000020
CapEff: 0000008000000020
CapBnd: 0000008000000020
CapAmb: 0000000000000000
NoNewPrivs: 1"

next; bundle "[\"/bin/sh\",\"-c\",\"grep -E '^Cap(Prm|Bnd)' /proc/self/status >$work/none\"]" ''
{ create; start; sleep 1; tr -s '\t' ' ' <none; } | check "no capabilities in the config, none for root" "create 0
start 0
CapPrm: 0000000000000000
CapBnd: 0000000000000000"

# No shell here, since that has files of its own. Left out is the directory that ls reads, and
# what Rosetta opens for a program, where that runs it.
next; bundle '["/bin/ls","-l","/proc/self/fd"]' ''
{ create 77</etc/hostname >open; start; sleep 1
  sed -n '/busybox$/d;/rosetta$/d;/\/fd$/d;s/.* \([0-9]*\) -> .*/\1/p' open; } |
  check "the program gets three files, and not the one of the caller" "start 0
0
1
2"

next; bundle '["/bin/none"]'
# The child and start both speak, and either can be first.
{ create; start; } | sort | check "a program that is not there" "create 0
lyrun: child: run: error 2 of Linux
lyrun: start: hear_run: error 2 of Linux
start 1"

next; bundle '["/bin/true"]' '"hostname":"x",' '' / 0
{ create; left; } | check "config refused: a name without uts" "lyrun: config.json: /hostname needs a uts namespace
create 1
host is host"

next; bundle '["/bin/true"]' '"hostname":"x",' ',{"type":"uts"}' / 0
{ create; left; } | check "write_maps fails, and nothing is left" "lyrun: create: write_maps: the system could not do it
create 1
host is host"

next; bundle '["/bin/true"]' "\"hostname\":\"$(head -c 99 /dev/zero | tr '\0' x)\","
{ create; left; } | check "set_name fails, and nothing is left" "lyrun: child: set_name: error 22 of Linux
lyrun: create: hear_ready: the other process ended before it answered
create 1
host is host"

next; bundle '["/bin/true"]' '"hostname":"x",' ',{"type":"uts"}' /none
{ create; start; } | check "lock_down fails" "create 0
lyrun: child: lock_down: error 2 of Linux
lyrun: start: hear_run: the other process ended before it answered
start 1"

# The child is the host's root, which is the user 5 inside. So its user does not change, and
# Linux alone would leave it every capability. With those it could enter the directory.
next; bundle '["/bin/true"]' '"hostname":"x",' ',{"type":"uts"}' "$work/other" 10 5 0
mkdir -m 700 other; chown 1:1000 other
{ create; start; } | check "a user that is not root has no power" "create 0
lyrun: child: lock_down: error 13 of Linux
lyrun: start: hear_run: the other process ended before it answered
start 1"

next; bundle '["/bin/true"]'
{ create; pkill -9 -f "create c$n "; sleep 1; start; } | check "the child was killed" "create 0
lyrun: start: find_child: error 6 of Linux
start 1"

next; bundle '["/bin/true"]'
{ create; rm "/run/lyrun/c$n/go"; echo >"/run/lyrun/c$n/go"; start; pkill -9 -f "create c$n "; } |
  check "a file in the place of the FIFO" "create 0
lyrun: start: find_child: this is no FIFO
start 1"

for i in 1 2 3 4 5 6 7 8; do
  next; rm -f ran; bundle "[\"/bin/sh\",\"-c\",\"echo ran >>$work/ran\"]"; create >/dev/null
  start >one & start >two & start >three & wait; sleep 0.2
  echo "$(cat one two three | grep -c 'start 0') $(cat ran)"
done | sort | uniq -c | sed 's/^ *//' | check "one of three starts at once wins" "8 1 ran"

# The number of the process differs each time.
ask() { timeout 20 "$lyrun" "$@" 2>&1 | sed 's/"pid":[1-9][0-9]*/"pid":N/'; }
pid_of() { cut -d' ' -f1 "/run/lyrun/$1/process"; }
n=50 # as for the other loops
next; bundle '["/bin/sleep","99"]'; c=c$n
{ ask state $c; create; ask state $c; ask delete $c; start; ask state $c; ask delete $c; ask kill $c NONE
  ask kill $c; sleep 0.3; ask state $c; ask kill $c 9; ask delete $c; ask state $c; ask delete $c; ask delete --force $c; } |
  check "a container from its first state to its last" "lyrun: state: there is no container with this ID
create 0
{\"ociVersion\":\"1.2.1\",\"id\":\"$c\",\"status\":\"created\",\"pid\":N,\"bundle\":\"$work/b$n\"}
lyrun: delete: the container has not stopped
start 0
{\"ociVersion\":\"1.2.1\",\"id\":\"$c\",\"status\":\"running\",\"pid\":N,\"bundle\":\"$work/b$n\"}
lyrun: delete: the container has not stopped
lyrun: kill: there is no such signal
{\"ociVersion\":\"1.2.1\",\"id\":\"$c\",\"status\":\"stopped\",\"bundle\":\"$work/b$n\"}
lyrun: kill: the container is neither created nor running
lyrun: state: there is no container with this ID
lyrun: delete: there is no container with this ID"

next; bundle '["/bin/sh","-c","sleep 98 & sleep 98"]' '' ',{"type":"pid"}'
{ create; start; sleep 0.3; ps -o args | grep -q 'sleep 98$' && echo runs; ask delete --force c$n; ps -o args | grep 'sleep 98$'; left; } |
  check "delete by force ends every process of a container" "create 0
start 0
runs
host is host"

# As containerd calls it.
next; bundle '["/bin/sleep","95"]'; c=c$n
# No pipe here: the container would hold it open.
of_runc() { timeout 9 "$lyrun" --root "$work/deep/root" --log "$work/log" --log-format json "$@" >said 2>&1; cat said; }
{ of_runc create --bundle "$work/b$n" --pid-file "$work/pid" $c; kill -0 "$(cat pid)" && echo "a process"; of_runc start $c
  of_runc state $c | grep -o running; ask state $c; of_runc start $c; cat log; of_runc delete --force $c; ls deep/root | wc -l
  of_runc create --bundle "$work/b$n" --pid-file /none/pid $c; of_runc state $c; } |
  check "the options of runc" "a process
running
lyrun: state: there is no container with this ID
lyrun: start: find_child: error 6 of Linux
{\"level\":\"error\",\"msg\":\"lyrun: start: find_child: error 6 of Linux\"}
0
lyrun: create: there is no such file
lyrun: state: there is no container with this ID"

# As if the process of the container were gone, and another one had its number.
next; bundle '["/bin/sleep","97"]'; c=c$n
{ create; start; sleep 96 & other=$!; real=$(pid_of $c); printf "$other 1 /b" >"/run/lyrun/$c/process"
  ask state $c; ask kill $c 9; ask delete --force $c; kill -0 $other && echo "the other one lives"; kill $other $real; } |
  check "no signal to another process with the same number" "create 0
start 0
{\"ociVersion\":\"1.2.1\",\"id\":\"$c\",\"status\":\"stopped\",\"bundle\":\"/b\"}
lyrun: kill: the container is neither created nor running
the other one lives"

n=100 # a loop before a pipe has an n of its own
for i in 1 2 3 4 5 6 7 8 9 10 11 12; do next; bundle '["/bin/true"]'; create; start; done | sort | uniq -c |
  sed 's/^ *//' | check "a program that ends at once has started" "12 create 0
12 start 0"

n=200; bundle '["/bin/true"]'
for i in .. a/b .hidden ''; do timeout 9 "$lyrun" create "$i" "b$n" 2>&1; done | uniq -c | sed 's/^ *//' |
  check "no ID that leads elsewhere" "4 usage: lyrun [--root DIR] [--log FILE] create [--bundle BUNDLE] [--pid-file FILE] ID | start ID | state ID | kill ID [SIGNAL] | delete [--force] ID"

next; bundle '["/bin/true"]'
{ chmod 777 /run/lyrun; create; chmod 700 /run/lyrun; chown 1 /run/lyrun; create; chown 0 /run/lyrun
  mv /run/lyrun /run/other; ln -s /run/other /run/lyrun; create; rm /run/lyrun; mv /run/other /run/lyrun; } | sort | uniq -c |
  sed 's/^ *//' | check "a directory that others could write" "3 create 1
3 lyrun: create: the root of lyrun is no directory that only its user can write"
