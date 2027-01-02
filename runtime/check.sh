#!/bin/sh
# Runs inside a throwaway amd64 Linux container as root.
set -eu
cd "$(dirname "$0")/.."
apk add -q gcc musl-dev linux-headers
gcc -O2 -Wall -Wextra -Werror -static -no-pie -Wl,--wrap=main out/lyrun.o runtime/sys.c -o out/lyrun
gcc -static -no-pie out/lyrun-oci.o -o out/lyrun-oci # for observe.sh

# The kernel refuses a new proc while the outer container hides parts of its own.
awk '$5 ~ "^/proc/" { print $5 }' /proc/self/mountinfo | sort -r | while read -r m; do umount "$m"; done

mkdir -p /r
cp -a /bin /lib /usr /etc /r/
touch /outside
failed=0
same() {
  if [ "$2" = "$3" ]; then echo "ok    $1: $2"; else echo "FAIL  $1: got '$2', want '$3'"; failed=1; fi
}
in_box() { out/lyrun /r sh -c "$1" 2>&1 || true; }
status() { code=0; out/lyrun "$@" >/dev/null 2>&1 || code=$?; echo "$code"; }

same "pid" "$(in_box 'echo $$')" 1
same "hostname" "$(in_box hostname)" lyrun
same "processes" "$(in_box 'ls /proc | grep -c "^[0-9]*$"')" 3
same "host file hidden" "$(in_box 'test -e /outside || echo hidden')" hidden
same "mounts" "$(in_box 'cut -d" " -f5 /proc/self/mountinfo | sort | tr "\n" " "')" "/ /dev /dev/null /dev/random /dev/urandom /dev/zero /proc "
same "effective caps" "$(in_box 'grep CapEff /proc/self/status | cut -f2')" 0000000000000000
same "bounding caps" "$(in_box 'grep CapBnd /proc/self/status | cut -f2')" 0000000000000000
same "no_new_privs" "$(in_box 'grep NoNewPrivs /proc/self/status | cut -f2')" 1
same "mount refused" "$(in_box 'mount -t tmpfs x /etc 2>/dev/null || echo refused')" refused
same "interfaces" "$(in_box 'ls /sys/class/net 2>/dev/null; tail -n +3 /proc/net/dev | cut -d: -f1 | tr -d " "' | grep -vc '^lo$' || true)" 0
same "descriptors" "$(out/lyrun /r sh -c 'test -e /proc/self/fd/9 || echo closed' 9</)" closed
same "exit status" "$(status /r sh -c 'exit 7')" 7
same "missing command" "$(status /r nope)" 127
same "missing rootfs" "$(status /none sh)" 125
exit $failed
