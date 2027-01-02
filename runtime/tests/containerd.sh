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
