// Each step returns 0 or errno. Their order is decided in steps.lyr, not here.
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/capability.h>
#include <sched.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/prctl.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

static char **args;

int __real_main(int argc, char **argv);

// Lyren cannot read arguments in a Linux program that links C, so C keeps them.
int __wrap_main(int argc, char **argv) {
  if (argc < 3) {
    fprintf(stderr, "usage: lyrun ROOTFS COMMAND [ARG...]\n");
    return 125;
  }
  args = argv;
  return __real_main(argc, argv);
}

static int put(const char *path, const char *text) {
  int fd = open(path, O_WRONLY | O_CLOEXEC);
  if (fd < 0) return errno;
  ssize_t n = write(fd, text, strlen(text));
  int error = n < 0 ? errno : 0;
  close(fd);
  return error;
}

// Returns only in the child, which is process 1 of the container.
int32_t lr_isolate(void) {
  char users[64], groups[64];
  int error;
  snprintf(users, sizeof users, "0 %u 1", geteuid());
  snprintf(groups, sizeof groups, "0 %u 1", getegid());
  if (unshare(CLONE_NEWUSER)) return errno;
  if ((error = put("/proc/self/setgroups", "deny"))) return error;
  if ((error = put("/proc/self/uid_map", users))) return error;
  if ((error = put("/proc/self/gid_map", groups))) return error;
  if (unshare(CLONE_NEWNS | CLONE_NEWPID | CLONE_NEWUTS | CLONE_NEWIPC |
              CLONE_NEWNET | CLONE_NEWCGROUP))
    return errno;
  if (sethostname("lyrun", 5)) return errno;

  pid_t child = fork();
  if (child < 0) return errno;
  if (child == 0) {
    // shortcut: a parent killed before this line leaves the child running, use a pidfd if it matters
    return prctl(PR_SET_PDEATHSIG, SIGKILL) ? errno : 0;
  }
  int status;
  while (waitpid(child, &status, 0) < 0)
    if (errno != EINTR) _exit(125);
  _exit(WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status));
}

static int device(const char *name) {
  char from[32], to[32];
  snprintf(from, sizeof from, "/dev/%s", name);
  snprintf(to, sizeof to, "dev/%s", name);
  int fd = open(to, O_CREAT | O_WRONLY | O_CLOEXEC, 0666);
  if (fd < 0) return errno;
  close(fd);
  return mount(from, to, NULL, MS_BIND, NULL) ? errno : 0;
}

int32_t lr_pivot(void) {
  static const char *const devices[] = {"null", "zero", "random", "urandom"};
  if (mount(NULL, "/", NULL, MS_REC | MS_PRIVATE, NULL)) return errno;
  if (mount(args[1], args[1], NULL, MS_BIND | MS_REC, NULL)) return errno;
  if (chdir(args[1])) return errno;
  if (mkdir("proc", 0555) && errno != EEXIST) return errno;
  if (mkdir("dev", 0755) && errno != EEXIST) return errno;
  if (mount("proc", "proc", "proc", MS_NOSUID | MS_NODEV | MS_NOEXEC, NULL)) return errno;
  if (mount("tmpfs", "dev", "tmpfs", MS_NOSUID | MS_NOEXEC, "mode=755,size=64k")) return errno;
  for (size_t i = 0; i < sizeof devices / sizeof *devices; i++) {
    int error = device(devices[i]);
    if (error) return error;
  }
  // With both paths the same the old root lands on top, so one umount removes it.
  if (syscall(SYS_pivot_root, ".", ".")) return errno;
  if (umount2(".", MNT_DETACH)) return errno;
  return chdir("/") ? errno : 0;
}

// An inherited directory descriptor would lead out of the new root.
// Rosetta has no close_range, so this walks the list.
static int close_on_exec(void) {
  DIR *list = opendir("/proc/self/fd");
  if (!list) return errno;
  int error = 0;
  struct dirent *entry;
  while ((entry = readdir(list))) {
    int fd = atoi(entry->d_name);
    if (fd > 2 && fcntl(fd, F_SETFD, FD_CLOEXEC)) error = errno;
  }
  closedir(list);
  return error;
}

int32_t lr_confine(void) {
  struct __user_cap_header_struct head = {_LINUX_CAPABILITY_VERSION_3, 0};
  struct __user_cap_data_struct none[2] = {0};
  if (prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0)) return errno;
  for (int cap = 0; prctl(PR_CAPBSET_READ, cap) >= 0; cap++)
    if (prctl(PR_CAPBSET_DROP, cap)) return errno;
  if (syscall(SYS_capset, &head, none)) return errno;
  return close_on_exec();
}

int32_t lr_exec(void) {
  char *env[] = {"PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin", NULL};
  execvpe(args[2], args + 2, env);
  return errno;
}

int32_t lr_fail(int32_t step, int32_t error) {
  static const char *const names[] = {"isolate", "pivot", "confine", "exec"};
  fprintf(stderr, "lyrun: %s: %s\n", names[step], strerror(error));
  _exit(step == 3 && error == ENOENT ? 127 : 125);
}
