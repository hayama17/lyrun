#!/bin/sh
# containerd.sh LYRUN, as root in a machine that may be broken: containerd makes, starts, stops
# and deletes containers with lyrun in the place of runc.
lyrun=$1
apk add -q containerd containerd-ctr || exit 1
# Linux refuses a new /proc while parts of this one are hidden.
awk '$5 ~ "^/proc/" { print $5 }' /proc/self/mountinfo | sort -r | while read -r m; do umount "$m"; done
mkdir -p /r/tmp; cp -a /bin /lib /r; chown -hR 1000:1000 /r
config() { # args
  cat >/config.json <<END
{"ociVersion":"1.2.1","root":{"path":"/r"},"hostname":"inside",
 "process":{"cwd":"/","noNewPrivileges":true,"args":$1,"env":["PATH=/bin"],"user":{"uid":0,"gid":0}},
 "linux":{"namespaces":[{"type":"user"},{"type":"uts"},{"type":"network"},{"type":"mount"},{"type":"ipc"},{"type":"pid"}],
  "uidMappings":[{"containerID":0,"hostID":1000,"size":10}],"gidMappings":[{"containerID":0,"hostID":1000,"size":10}]}}
END
}
# Linux refuses a new /sys too while parts of this one are hidden.
awk '$5 ~ "^/sys/" && $5 != "/sys/fs/cgroup" { print $5 }' /proc/self/mountinfo | sort -r | while read -r m; do umount "$m"; done
# No cgroup hands a controller down while a process is in it.
mkdir -p /sys/fs/cgroup/init; while read -r p; do echo "$p" >/sys/fs/cgroup/init/cgroup.procs; done </sys/fs/cgroup/cgroup.procs 2>/dev/null
containerd >/containerd.log 2>&1 &
i=0; until ctr version >/dev/null 2>&1; do i=$((i + 1)); [ $i -gt 100 ] && break; sleep 0.1; done
run() { timeout 20 ctr run --runc-binary "$lyrun" --config /config.json "$@" 2>&1; echo "exit $?"; }
check() { # title, what was wanted; what was found comes in
  found=$(cat)
  if [ "$found" = "$2" ]; then echo "ok   $1"; else echo "FAIL $1"; echo "$found" | sed 's/^/     /'; tail -5 /containerd.log; fi
}

config '["/bin/sh","-c","echo $$ $(hostname) $(/bin/busybox id -u); exit 3"]'
{ run --rm one; ctr container ls -q; ls /run/containerd/runc/default | wc -l; } |
  check "containerd runs a container to its end" "1 inside 0
exit 3
0"

config '["/bin/sleep","99"]'
{ run -d two; ctr task ls | awk '/two/ { print $3 }'; timeout 10 ctr task kill -s KILL two; sleep 1
  ctr task ls | awk '/two/ { print $3 }'; timeout 10 ctr task rm two 2>&1 | grep -o 'exit status.*'; ctr container rm two; ls /run/containerd/runc/default | wc -l; } |
  check "containerd stops a container and deletes it" "exit 0
RUNNING
STOPPED
0"

config '["/bin/none"]'
run --rm three | grep -o 'start: hear_run: error 2 of Linux' | sort -u | check "containerd hears why a container did not start" "start: hear_run: error 2 of Linux"

# An image, made here to need no network. ctr writes the whole config for it.
sum() { sha256sum "$1" | cut -d' ' -f1; }
blob() { h=$(sum "$1"); cp "$1" "/i/blobs/sha256/$h"; echo "\"digest\":\"sha256:$h\",\"size\":$(stat -c %s "$1")"; }
mkdir -p /i/blobs/sha256 /l/etc /l/tmp; cp -a /bin /lib /l; printf 'root:x:0:0:root:/root:/bin/sh\n' >/l/etc/passwd; printf 'root:x:0:root\nten:x:10:root\n' >/l/etc/group
tar -C /l -cf /layer .; layer=$(blob /layer)
echo "{\"architecture\":\"amd64\",\"os\":\"linux\",\"config\":{\"Env\":[\"PATH=/bin\"],\"Cmd\":[\"/bin/sh\"]},\"rootfs\":{\"type\":\"layers\",\"diff_ids\":[\"sha256:$(sum /layer)\"]}}" >/c
echo "{\"schemaVersion\":2,\"mediaType\":\"application/vnd.oci.image.manifest.v1+json\",\"config\":{\"mediaType\":\"application/vnd.oci.image.config.v1+json\",$(blob /c)},\"layers\":[{\"mediaType\":\"application/vnd.oci.image.layer.v1.tar\",$layer}]}" >/m
echo "{\"schemaVersion\":2,\"manifests\":[{\"mediaType\":\"application/vnd.oci.image.manifest.v1+json\",$(blob /m),\"annotations\":{\"io.containerd.image.name\":\"test/image:1\"}}]}" >/i/index.json
echo '{"imageLayoutVersion":"1.0.0"}' >/i/oci-layout; tar -C /i -cf /image .
# No overlay can lie on that of the machine itself, so ctr run unpacks it with native, by copies.
ctr image import --no-unpack /image >/import.log 2>&1 || cat /import.log
{ timeout 30 ctr run --rm --snapshotter native --runc-binary "$lyrun" --uidmap 0:1000:65536 --gidmap 0:1000:65536 --memory-limit 50000000 test/image:1 four \
    sh -c 'b=/bin/busybox; echo "$$ $($b id -u) $($b awk "/^Groups/ { print \$2, \$3 }" /proc/self/status) $(ulimit -n)"; $b awk "\$5 != \"/\" && \$5 !~ \"^/dev/(null|zero|full|random|urandom|tty)$\" { print \$5 }" /proc/self/mountinfo | $b grep -cE "^/(proc|dev|dev/pts|dev/shm|dev/mqueue|sys|run)$"; exit 5' 2>&1; echo "exit $?"
  ls /sys/fs/cgroup/default 2>/dev/null | grep -c four; } |
  check "containerd runs an image with the config of ctr" "1 0 0 10 1024
7
exit 5
0"
