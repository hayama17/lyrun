#!/bin/sh
# Records what out/lyrun does to namespaces and host names, in a throwaway arm64 container
# with Rosetta: an amd64 one cannot trace. check.sh builds out/lyrun. The records stay in
# out/records.
set -eu
cd "$(dirname "$0")/.."
apk add -q gcc musl-dev linux-headers
gcc -O2 -Wall -Wextra -Werror runtime/observe.c -o /observe
awk '$5 ~ "^/proc/" { print $5 }' /proc/self/mountinfo | sort -r | while read -r m; do umount "$m"; done
mkdir -p /r out/records
cp -a /bin /lib /usr /etc /r/
hostname first
failed=0

# name of the record, exit status, command; the expected record is read from stdin. The last
# line counts the other calls, which depend on the C library and on Rosetta.
record() {
  name=$1 want=$2; shift 2
  code=0; /observe "out/records/$name" "$@" >/dev/null 2>&1 || code=$?
  sed '$d' "out/records/$name" >/got; cat >/want
  if [ "$code" = "$want" ] && tail -n 1 "out/records/$name" | grep -q '^others ' && cmp -s /got /want
  then echo "ok    recorded: $name"
  else echo "FAIL  recorded: $name, exit $code"; diff /want /got || true; failed=1; fi
}

record launch 0 out/lyrun /r true <<'END'
task t0 user0,uts0,net0
names uts0="first"
exec t0
call t0 unshare user -> ok | user0,uts0,net0 -> user1,uts0,net0 | uts0="first"
call t0 unshare uts,net,pid,mount,ipc,cgroup -> ok | user1,uts0,net0 -> user1,uts1,net1 | uts0="first" uts1="first"
call t0 sethostname "lyrun" -> ok | user1,uts1,net1 -> user1,uts1,net1 | uts0="first" uts1="lyrun"
task t1 user1,uts1,net1
call t0 clone - -> t1 | user1,uts1,net1 -> user1,uts1,net1 | uts0="first" uts1="lyrun"
exec t1
end t1 exit 0
end t0 exit 0
END

record pivot-fails 125 out/lyrun /none true <<'END'
task t0 user0,uts0,net0
names uts0="first"
exec t0
call t0 unshare user -> ok | user0,uts0,net0 -> user1,uts0,net0 | uts0="first"
call t0 unshare uts,net,pid,mount,ipc,cgroup -> ok | user1,uts0,net0 -> user1,uts1,net1 | uts0="first" uts1="first"
call t0 sethostname "lyrun" -> ok | user1,uts1,net1 -> user1,uts1,net1 | uts0="first" uts1="lyrun"
task t1 user1,uts1,net1
call t0 clone - -> t1 | user1,uts1,net1 -> user1,uts1,net1 | uts0="first" uts1="lyrun"
end t1 exit 125
end t0 exit 125
END

limit=$(cat /proc/sys/user/max_uts_namespaces)
echo 0 >/proc/sys/user/max_uts_namespaces
record no-uts-namespace 125 out/lyrun /r true <<'END'
task t0 user0,uts0,net0
names uts0="first"
exec t0
call t0 unshare user -> ok | user0,uts0,net0 -> user1,uts0,net0 | uts0="first"
call t0 unshare uts,net,pid,mount,ipc,cgroup -> error 28 | user1,uts0,net0 -> user1,uts0,net0 | uts0="first"
end t0 exit 125
END
echo "$limit" >/proc/sys/user/max_uts_namespaces

limit=$(cat /proc/sys/user/max_user_namespaces)
echo 0 >/proc/sys/user/max_user_namespaces
record no-user-namespace 125 out/lyrun /r true <<'END'
task t0 user0,uts0,net0
names uts0="first"
exec t0
call t0 unshare user -> error 28 | user0,uts0,net0 -> user0,uts0,net0 | uts0="first"
end t0 exit 125
END
echo "$limit" >/proc/sys/user/max_user_namespaces

# lyrun does neither of these. They show that the record would have them: a write through
# /proc, and one of the name that is there already.
record other-writes 0 unshare -u sh -c 'echo x >/proc/sys/kernel/hostname; exec hostname x' <<'END'
task t0 user0,uts0,net0
names uts0="first"
exec t0
call t0 unshare uts -> ok | user0,uts0,net0 -> user0,uts1,net0 | uts0="first" uts1="first"
exec t0
call t0 write_hostname_file "x\x0a" -> ok | user0,uts1,net0 -> user0,uts1,net0 | uts0="first" uts1="x"
exec t0
call t0 sethostname "x" -> ok | user0,uts1,net0 -> user0,uts1,net0 | uts0="first" uts1="x"
end t0 exit 0
END
exit $failed
