#!/bin/sh
# Records what out/lyrun does to namespaces and host names, in a throwaway arm64 container
# with Rosetta: an amd64 one cannot trace. test.sh links out/lyrun. The records stay in
# out/records.
set -eu
cd "$(dirname "$0")/.."
apk add -q gcc musl-dev linux-headers
gcc -O2 -Wall -Wextra -Werror runtime/observe.c -o /observe
awk '$5 ~ "^/proc/" { print $5 }' /proc/self/mountinfo | sort -r | while read -r m; do umount "$m"; done
mkdir -p out/records
hostname first
failed=0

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
 "linux":{"namespaces":[{"type":"user"},{"type":"uts"},{"type":"network"},
  {"type":"mount"},{"type":"ipc"},{"type":"pid"}],
  "uidMappings":[{"containerID":0,"hostID":1000,"size":10}],"gidMappings":[{"containerID":0,"hostID":1000,"size":10}]}}
END
for_model create-and-start 0 sh -c "$PWD/out/lyrun create c /b && exec $PWD/out/lyrun start c"

# Linux makes no namespace: the name of the host is never written.
for kind in user uts; do
  limit=$(cat "/proc/sys/user/max_${kind}_namespaces")
  echo 0 >"/proc/sys/user/max_${kind}_namespaces"
  for_model no-namespace 1 "$PWD/out/lyrun" create "no-$kind" /b
  echo "$limit" >"/proc/sys/user/max_${kind}_namespaces"
done
exit $failed
