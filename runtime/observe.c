// Runs a command and writes down, from outside, what it does to its namespaces and to host
// names. lyrun does not take part, so it cannot leave a call out of the record.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <linux/nsfs.h>
#include <sched.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/ptrace.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <unistd.h>

enum { USER, UTS, NET, MOUNT, IPC, PID, KINDS };
// The files in /proc/PID/ns. The last is the one that unshare and setns change.
static const char *const kinds[KINDS] = {"user", "uts", "net", "mnt", "ipc", "pid_for_children"};

// An open descriptor keeps the namespace, so its inode number is not given to another one.
static struct space { ino_t inode; int fd; } spaces[KINDS][64];
static int known[KINDS];

typedef struct { int in[KINDS]; } place;
static struct task { pid_t pid; int alive, born; long call; uint64_t args[6]; place before; char text[512]; } tasks[256];
static int seen;
static long others[1024];
static FILE *out;

static void die(const char *what) { perror(what); exit(2); }

static int space_of(int fd, int kind) {
  struct stat s;
  if (fd < 0 || fstat(fd, &s)) die(kinds[kind]);
  for (int i = 0; i < known[kind]; i++)
    if (spaces[kind][i].inode == s.st_ino) { close(fd); return i; }
  if (known[kind] == 64) { fprintf(stderr, "too many namespaces\n"); exit(2); }
  spaces[kind][known[kind]] = (struct space){s.st_ino, fd};
  return known[kind]++;
}

static int space(pid_t pid, int kind) {
  char path[64];
  snprintf(path, sizeof path, "/proc/%d/ns/%s", pid, kinds[kind]);
  return space_of(open(path, O_RDONLY | O_CLOEXEC), kind);
}

static place where(pid_t pid) {
  place p;
  for (int k = 0; k < KINDS; k++) p.in[k] = space(pid, k);
  return p;
}

static void say(place p) {
  fprintf(out, "user%d,uts%d,net%d,mount%d,ipc%d,pid%d", p.in[USER], p.in[UTS], p.in[NET], p.in[MOUNT], p.in[IPC], p.in[PID]);
}

// Host names may hold any byte, and a record is one line.
static void quote(const char *s, size_t n) {
  fputc('"', out);
  for (size_t i = 0; i < n; i++)
    if (s[i] < ' ' || s[i] > '~' || s[i] == '"' || s[i] == '\\') fprintf(out, "\\x%02x", (unsigned char)s[i]);
    else fputc(s[i], out);
  fputc('"', out);
}

// The names of all UTS namespaces seen so far, each read from inside, and their owners.
static void say_names(void) {
  for (int i = 0; i < known[UTS]; i++) {
    struct utsname u;
    if (setns(spaces[UTS][i].fd, CLONE_NEWUTS) || uname(&u)) die("read a host name");
    fprintf(out, " uts%d=", i);
    quote(u.nodename, strlen(u.nodename));
    fprintf(out, "@user%d", space_of(ioctl(spaces[UTS][i].fd, NS_GET_USERNS), USER));
  }
  if (setns(spaces[UTS][0].fd, CLONE_NEWUTS)) die("return to the first UTS namespace");
}

static struct task *find(pid_t pid) {
  for (int i = 0; i < seen; i++) if (tasks[i].alive && tasks[i].pid == pid) return &tasks[i];
  return NULL;
}

static struct task *add(pid_t pid) {
  struct task *t = find(pid);
  if (t) return t;
  if (seen == 256) { fprintf(stderr, "too many tasks\n"); exit(2); }
  tasks[seen] = (struct task){.pid = pid, .alive = 1, .call = -1};
  return &tasks[seen++];
}
static int number(struct task *t) { return (int)(t - tasks); }

// All of it or nothing, so that a short read does not pass for what the caller wrote.
static int copy(pid_t pid, uint64_t from, void *to, size_t n) {
  char path[64];
  snprintf(path, sizeof path, "/proc/%d/mem", pid);
  int fd = open(path, O_RDONLY | O_CLOEXEC);
  if (fd < 0) return 0;
  ssize_t got = pread(fd, to, n, (off_t)from);
  close(fd);
  return got == (ssize_t)n;
}

static void quote_from(pid_t pid, uint64_t from, uint64_t n) {
  char text[65];
  if (n > sizeof text) n = sizeof text;
  if (copy(pid, from, text, n)) quote(text, n);
  else fprintf(out, "unreadable");
}

static void flags(uint64_t f) {
  static const struct { uint64_t bit; const char *name; } names[] = {
    {CLONE_NEWUSER, "user"}, {CLONE_NEWUTS, "uts"}, {CLONE_NEWNET, "net"}, {CLONE_NEWPID, "pid"},
    {CLONE_NEWNS, "mount"}, {CLONE_NEWIPC, "ipc"}, {CLONE_NEWCGROUP, "cgroup"},
    {CLONE_FILES, "files"}, {CLONE_FS, "fs"}, {CLONE_THREAD, "thread"}, {CLONE_VM, "memory"}};
  const char *comma = "";
  for (size_t i = 0; i < sizeof names / sizeof *names; i++)
    if (f & names[i].bit) { fprintf(out, "%s%s", comma, names[i].name); comma = ","; }
  if (!*comma) fputc('-', out);
}

// True if the descriptor is the file of this name. The caller may see it at another path.
static int is_name_file(pid_t pid, uint64_t fd) {
  char path[64], to[PATH_MAX];
  snprintf(path, sizeof path, "/proc/%d/fd/%d", pid, (int)fd);
  ssize_t n = readlink(path, to, sizeof to - 1);
  if (n < 0) return 0;
  to[n] = 0;
  const char *end = "/sys/kernel/hostname";
  return (size_t)n >= strlen(end) && !strcmp(to + n - strlen(end), end);
}

// What the call asks for, or nothing if it has no part in this record.
static int describe(struct task *t) {
  uint64_t *a = t->args, f = 0;
  switch (t->call) {
  case SYS_unshare: fprintf(out, "unshare "); flags(a[0]); return 1;
  case SYS_clone: fprintf(out, "clone "); flags(a[0]); return 1;
#ifdef SYS_fork
  case SYS_fork: case SYS_vfork: fprintf(out, "clone -"); return 1;
#endif
  case SYS_clone3:
    if (!copy(t->pid, a[0], &f, sizeof f)) fprintf(out, "clone unreadable");
    else { fprintf(out, "clone "); flags(f); }
    return 1;
  case SYS_setns: fprintf(out, "setns "); flags(a[1]); return 1;
  case SYS_sethostname: case SYS_setdomainname:
    fprintf(out, t->call == SYS_sethostname ? "sethostname " : "setdomainname ");
    quote_from(t->pid, a[0], a[1]);
    return 1;
  case SYS_write: case SYS_writev: case SYS_pwrite64: case SYS_pwritev: case SYS_pwritev2:
    if (!is_name_file(t->pid, a[0])) return 0;
    fprintf(out, "write_hostname_file ");
    if (t->call == SYS_write || t->call == SYS_pwrite64) quote_from(t->pid, a[1], a[2]);
    else fprintf(out, "unreadable");
    return 1;
  }
  return 0;
}

static void enter(struct task *t, struct __ptrace_syscall_info *i) {
  t->call = (long)i->entry.nr;
  for (int k = 0; k < 6; k++) t->args[k] = i->entry.args[k];
  FILE *to = out;
  t->text[0] = 0;
  out = fmemopen(t->text, sizeof t->text, "w");
  if (!out) die("fmemopen");
  int kept = describe(t);
  fclose(out);
  out = to;
  if (kept) t->before = where(t->pid);
  else {
    t->text[0] = 0;
    others[t->call >= 0 && t->call < 1023 ? t->call : 1023]++;
  }
}

static void leave(struct task *t, struct __ptrace_syscall_info *i) {
  if (t->call >= 0 && t->text[0]) {
    place after = where(t->pid);
    fprintf(out, "call t%d %s -> ", number(t), t->text);
    if (i->exit.is_error) fprintf(out, "error %d", (int)-i->exit.rval);
    else if (!strncmp(t->text, "clone", 5)) {
      struct task *child = add((pid_t)i->exit.rval);
      // The child may not have stopped yet, and its namespaces belong in this line.
      if (!child->born) where(child->pid);
      fprintf(out, "t%d", number(child));
    } else fprintf(out, "ok");
    fprintf(out, " | ");
    say(t->before);
    fprintf(out, " -> ");
    say(after);
    fprintf(out, " |");
    say_names();
    fprintf(out, "\n");
  }
  t->call = -1;
}

// A child can stop before the call that made it returns. Its number is the same either way.
static void birth(struct task *t) {
  t->born = 1;
  fprintf(out, "task t%d ", number(t));
  say(where(t->pid));
  fprintf(out, "\n");
}

int main(int argc, char **argv) {
  if (argc < 3) { fprintf(stderr, "usage: observe RECORD COMMAND [ARG...]\n"); return 2; }
  if (!(out = fopen(argv[1], "we"))) die(argv[1]);
  pid_t first = fork();
  if (first < 0) die("fork");
  if (first == 0) {
    if (ptrace(PTRACE_TRACEME, 0, 0, 0)) _exit(126);
    raise(SIGSTOP);
    execvp(argv[2], argv + 2);
    _exit(127);
  }
  int status, result = 2;
  if (waitpid(first, &status, 0) != first || !WIFSTOPPED(status)) die("start");
  long options = PTRACE_O_TRACESYSGOOD | PTRACE_O_EXITKILL | PTRACE_O_TRACECLONE |
                 PTRACE_O_TRACEFORK | PTRACE_O_TRACEVFORK | PTRACE_O_TRACEEXEC;
  if (ptrace(PTRACE_SETOPTIONS, first, 0, options)) die("trace");
  birth(add(first));
  fprintf(out, "names");
  say_names();
  fprintf(out, "\n");
  if (ptrace(PTRACE_SYSCALL, first, 0, 0)) die("continue");

  for (pid_t pid; (pid = waitpid(-1, &status, __WALL)) > 0;) {
    struct task *t = add(pid);
    if (!WIFSTOPPED(status)) {
      fprintf(out, "end t%d %s %d\n", number(t), WIFEXITED(status) ? "exit" : "signal",
              WIFEXITED(status) ? WEXITSTATUS(status) : WTERMSIG(status));
      if (pid == first) result = WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
      t->alive = 0;
      continue;
    }
    int sig = WSTOPSIG(status), event = status >> 16;
    if (!t->born) {
      birth(t);
      if (sig == SIGSTOP) sig = 0;
    } else if (sig == (SIGTRAP | 0x80)) {
      struct __ptrace_syscall_info i;
      if (ptrace(PTRACE_GET_SYSCALL_INFO, pid, sizeof i, &i) <= 0) die("read a call");
      if (i.op == PTRACE_SYSCALL_INFO_ENTRY) enter(t, &i);
      else if (i.op == PTRACE_SYSCALL_INFO_EXIT) leave(t, &i);
      sig = 0;
    } else if (event) {
      if (event == PTRACE_EVENT_EXEC) fprintf(out, "exec t%d\n", number(t));
      sig = 0;
    }
    if (ptrace(PTRACE_SYSCALL, pid, 0, sig) && errno != ESRCH) die("continue");
  }
  // Nothing is left out silently: these calls were made and not looked at.
  fprintf(out, "others");
  for (int i = 0; i < 1024; i++) if (others[i]) fprintf(out, " %d:%ld", i, others[i]);
  fprintf(out, "\n");
  return fclose(out) ? 2 : result;
}
