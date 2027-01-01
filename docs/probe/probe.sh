apk add -q containerd containerd-ctr runc
containerd --version; runc --version | head -1
cat /sys/fs/cgroup/cgroup.controllers
awk '$5 ~ "^/proc/" { print $5 }' /proc/self/mountinfo | sort -r | while read -r m; do umount "$m"; done
# cgroup v2 refuses children with controllers while the parent still holds processes.
mkdir -p /sys/fs/cgroup/init
while read -r p; do echo "$p" >/sys/fs/cgroup/init/cgroup.procs; done </sys/fs/cgroup/cgroup.procs 2>/dev/null
sed 's/^/+/; s/ / +/g' /sys/fs/cgroup/cgroup.controllers >/sys/fs/cgroup/cgroup.subtree_control
mkdir -p /r && cp -a /bin /lib /usr /etc /r/ && mkdir -p /r/proc /r/dev /r/sys /r/run /r/tmp
cp /w/spy.sh /spy && chmod +x /spy
containerd >/w/containerd.log 2>&1 &
i=0; until ctr version >/dev/null 2>&1; do i=$((i+1)); [ $i -gt 100 ] && break; sleep 0.1; done
ctr version | tail -3
echo "== run"; timeout 20 ctr run --rm --runc-binary /spy --env PATH=/usr/bin:/bin --rootfs /r one sh -c 'echo hello; id -u; exit 3'; echo "exit $?"
echo "== detached"; timeout 20 ctr run -d --runc-binary /spy --env PATH=/usr/bin:/bin --rootfs /r two sleep 100; echo "exit $?"
ctr task ls
timeout 10 ctr task kill -s KILL two; sleep 1; ctr task ls; timeout 10 ctr task rm two; ctr c rm two; ctr c ls
