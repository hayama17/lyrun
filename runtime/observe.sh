#!/bin/sh
# Records what out/lyrun does to namespaces and host names, in a throwaway arm64 container
# with Rosetta: an amd64 one cannot trace. check.sh links out/lyrun and out/lyrun-oci. The records stay in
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
names uts0="first"@user0
exec t0
call t0 unshare user -> ok | user0,uts0,net0 -> user1,uts0,net0 | uts0="first"@user0
call t0 unshare uts,net,pid,mount,ipc,cgroup -> ok | user1,uts0,net0 -> user1,uts1,net1 | uts0="first"@user0 uts1="first"@user1
call t0 sethostname "lyrun" -> ok | user1,uts1,net1 -> user1,uts1,net1 | uts0="first"@user0 uts1="lyrun"@user1
task t1 user1,uts1,net1
call t0 clone - -> t1 | user1,uts1,net1 -> user1,uts1,net1 | uts0="first"@user0 uts1="lyrun"@user1
exec t1
end t1 exit 0
end t0 exit 0
END

record pivot-fails 125 out/lyrun /none true <<'END'
task t0 user0,uts0,net0
names uts0="first"@user0
exec t0
call t0 unshare user -> ok | user0,uts0,net0 -> user1,uts0,net0 | uts0="first"@user0
call t0 unshare uts,net,pid,mount,ipc,cgroup -> ok | user1,uts0,net0 -> user1,uts1,net1 | uts0="first"@user0 uts1="first"@user1
call t0 sethostname "lyrun" -> ok | user1,uts1,net1 -> user1,uts1,net1 | uts0="first"@user0 uts1="lyrun"@user1
task t1 user1,uts1,net1
call t0 clone - -> t1 | user1,uts1,net1 -> user1,uts1,net1 | uts0="first"@user0 uts1="lyrun"@user1
end t1 exit 125
end t0 exit 125
END

limit=$(cat /proc/sys/user/max_uts_namespaces)
echo 0 >/proc/sys/user/max_uts_namespaces
record no-uts-namespace 125 out/lyrun /r true <<'END'
task t0 user0,uts0,net0
names uts0="first"@user0
exec t0
call t0 unshare user -> ok | user0,uts0,net0 -> user1,uts0,net0 | uts0="first"@user0
call t0 unshare uts,net,pid,mount,ipc,cgroup -> error 28 | user1,uts0,net0 -> user1,uts0,net0 | uts0="first"@user0
end t0 exit 125
END
echo "$limit" >/proc/sys/user/max_uts_namespaces

limit=$(cat /proc/sys/user/max_user_namespaces)
echo 0 >/proc/sys/user/max_user_namespaces
record no-user-namespace 125 out/lyrun /r true <<'END'
task t0 user0,uts0,net0
names uts0="first"@user0
exec t0
call t0 unshare user -> error 28 | user0,uts0,net0 -> user0,uts0,net0 | uts0="first"@user0
end t0 exit 125
END
echo "$limit" >/proc/sys/user/max_user_namespaces

# The records that proof/linux/records/check.sh holds against the model. Who ends first and
# which line of a clone comes first can change.
told() { sed -e '/^end /d' -e '/^exec /d' -e 's/^others .*/others/' "$1" | sort; }
for_model() {
  name=$1 want=$2; shift 2
  code=0; timeout 20 /observe "out/records/$name" "$@" >/dev/null 2>&1 || code=$?
  told "out/records/$name" >/got; told "proof/linux/records/$name.txt" >/want
  if [ "$code" = "$want" ] && cmp -s /got /want; then echo "ok    recorded for the model: $name"
  else echo "FAIL  recorded for the model: $name, exit $code"; diff /want /got || true; failed=1; fi
}

# lyrun does neither of these. They show that the record would have them: a write through
# /proc, and one of the name that is there already.
for_model other-writes 0 unshare -u sh -c 'echo x >/proc/sys/kernel/hostname; exec hostname x'

hostname host
for_model refused-rename 1 unshare -U hostname x

mkdir -p /b
cat >/b/config.json <<'END'
{"ociVersion":"1.2.1","root":{"path":"/"},"hostname":"inside",
 "process":{"cwd":"/","noNewPrivileges":true,"args":["/bin/true"],"user":{"uid":0,"gid":0}},
 "linux":{"namespaces":[{"type":"user"},{"type":"uts"},{"type":"network"}],
  "uidMappings":[{"containerID":0,"hostID":1000,"size":10}],"gidMappings":[{"containerID":0,"hostID":1000,"size":10}]}}
END
for_model create-and-start 0 sh -c "$PWD/out/lyrun-oci create c /b && $PWD/out/lyrun-oci start c; exit \$?"
exit $failed
