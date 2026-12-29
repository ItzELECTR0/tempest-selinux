// Linux and libselinux ABI glue. All commands are executed directly, without a shell.
#define _GNU_SOURCE
#include <sys/mman.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/openat2.h>
#include <pwd.h>
#include <poll.h>
#include <selinux/context.h>
#include <selinux/label.h>
#include <selinux/selinux.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/inotify.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

static int safe_open(const char *path, unsigned flags) {
    struct open_how how = { .flags = flags | O_CLOEXEC, .resolve = RESOLVE_NO_SYMLINKS };
    return syscall(SYS_openat2, AT_FDCWD, path, &how, sizeof how);
}

DIR *open_dir(const char *path) {
    int fd = safe_open(path, O_RDONLY | O_DIRECTORY);
    if (fd < 0) return NULL;
    DIR *dir = fdopendir(fd);
    if (!dir) close(fd);
    return dir;
}

const char *next_name(DIR *dir) {
    struct dirent *entry = readdir(dir);
    return entry ? entry->d_name : NULL;
}

// Descriptors are stable across scans on one inotify instance. Existing clean
// leaves need no stat or label lookups. Forget moved/deleted directories.
enum { SEEN = 1, DIRTY = 2, LEAF = 4, ACTIVE = 8 };
static unsigned char *marks;
static size_t capacity;

int watch_dir(int fd, DIR *dir, int leaf) {
    char link[64];
    snprintf(link, sizeof link, "/proc/self/fd/%d", dirfd(dir));
    unsigned mask = IN_CREATE | IN_MOVED_TO | IN_MOVE_SELF | IN_DELETE_SELF | IN_MASK_ADD;
    if (leaf) mask |= IN_CLOSE_WRITE | IN_ATTRIB;
    int wd = inotify_add_watch(fd, link, mask);
    if (wd < 0) return -1;
    if ((size_t)wd >= capacity) {
        size_t size = (size_t)wd * 2 + 32;
        unsigned char *next = realloc(marks, size);
        if (!next) return -1;
        memset(next + capacity, 0, size - capacity);
        marks = next;
        capacity = size;
    }
    int check = leaf && (!(marks[wd] & LEAF) || (marks[wd] & DIRTY));
    marks[wd] |= ACTIVE | SEEN;
    if (leaf) marks[wd] = ACTIVE | SEEN | LEAF;
    return check;
}

int new_monitor(void) { return inotify_init1(IN_CLOEXEC | IN_NONBLOCK); }

static int drain(int fd) {
    char data[65536] __attribute__((aligned(__alignof__(struct inotify_event))));
    int dirty = 0;
    for (;;) {
        ssize_t n = read(fd, data, sizeof data);
        if (n < 0 && errno == EINTR) continue;
        if (n < 0 && errno == EAGAIN) return dirty;
        if (n <= 0) return -1;
        for (char *p = data; p < data + n;) {
            struct inotify_event *ev = (void *)p;
            p += sizeof *ev + ev->len;
            if (ev->mask & IN_Q_OVERFLOW) {
                for (size_t i = 0; i < capacity; ++i) if (marks[i]) marks[i] |= DIRTY;
                dirty = 1;
                continue;
            }
            if ((size_t)ev->wd >= capacity || !marks[ev->wd]) continue;
            if (ev->mask & IN_IGNORED) {
                marks[ev->wd] = 0;
                dirty = 1;
            } else if ((marks[ev->wd] & LEAF) ||
                       (ev->mask & (IN_ISDIR | IN_MOVE_SELF | IN_DELETE_SELF))) {
                marks[ev->wd] |= DIRTY;
                dirty = 1;
            }
        }
    }
}

int changed(int fd) {
    for (size_t i = 0; i < capacity; ++i) {
        if (marks[i] && !(marks[i] & SEEN)) {
            inotify_rm_watch(fd, (int)i);
            marks[i] = 0;
        }
        marks[i] &= ~SEEN;
    }
    struct pollfd p = {fd, POLLIN, 0};
    for (;;) {
        if (poll(&p, 1, -1) == -1) {
            if (errno == EINTR) continue;
            return -1;
        }
        int result = drain(fd);
        if (result < 0) return -1;
        if (result) {
            usleep(300000);
            return drain(fd) < 0 ? -1 : 0;
        }
    }
}

int active_boolean(const char *name) {
    errno = 0;
    int value = security_get_boolean_active(name);
    return value < 0 && errno == ENOENT ? -2 : value;
}

int desktop_domain(void) {
    char *raw = NULL;
    if (getcon_raw(&raw) < 0) return 0;
    context_t ctx = context_new(raw);
    freecon(raw);
    if (!ctx) return 0;
    int ok = !strcmp(context_type_get(ctx), "unconfined_t");
    context_free(ctx);
    return ok;
}

static struct selabel_handle *labels;
int labels_start(void) {
    if (security_get_boolean_active("tempest_wine_loaders") < 0) return -1;
    labels = selabel_open(SELABEL_CTX_FILE, NULL, 0);
    return labels ? 0 : -1;
}
void labels_end(void) { selabel_close(labels); }

// Pin the inode, including while ProtonPlus swaps whole directories.
// O_PATH avoids opening FIFOs, untrusted devices or executable content for I/O.
// Result: -1 error, 0 absent/ineligible, 1 current, 2 pending or repaired.
int check_inode(const char *path, const char *type, int directory, int loader, int custom, int apply) {
    int fd = safe_open(path, O_PATH);
    if (fd < 0) return errno == ENOENT || errno == ENOTDIR || errno == ELOOP ? 0 : -1;
    char link[64], *raw = NULL, *expected = NULL;
    context_t actual = NULL, target = NULL;
    struct stat st;
    int result = -1;
    if (fstat(fd, &st)) goto out;
    if (st.st_uid != getuid() || (loader && !(st.st_mode & 0111)) ||
        (directory ? !S_ISDIR(st.st_mode) : (!S_ISREG(st.st_mode) || st.st_nlink != 1))) {
        result = 0;
        goto out;
    }
    snprintf(link, sizeof link, "/proc/self/fd/%d", fd);
    if (getfilecon_raw(link, &raw) < 0 || !(actual = context_new(raw))) goto out;
    if (!strcmp(context_type_get(actual), type)) {
        result = 1;
        goto out;
    }
    if (!custom) {
        if (selabel_lookup_raw(labels, &expected, path, st.st_mode) ||
            !(target = context_new(expected)) || strcmp(context_type_get(target), type)) {
            fprintf(stderr, "Unexpected policy default for %s\n", path);
            goto out;
        }
    }
    // Preserve identity, role and MCS range. Never copy a path's default range.
    if (apply && (context_type_set(actual, type) || setfilecon_raw(link, context_str(actual)))) {
        perror(path);
        goto out;
    }
    result = 2;
out:
    if (target) context_free(target);
    if (actual) context_free(actual);
    freecon(expected);
    freecon(raw);
    close(fd);
    return result;
}

unsigned account_uid(const char *name) {
    const struct passwd *pw = getpwnam(name);
    return pw && !strcmp(pw->pw_name, name) ? pw->pw_uid : 0;
}

int tool_json;

// Return 0 on success. A non-null buffer requests bounded stdout capture.
int invoke(const char *const *argv, char *out, size_t size) {
    int fds[2];
    if (out && pipe2(fds, O_CLOEXEC)) return -1;
    pid_t pid = fork();
    if (!pid) {
        if (out) {
            close(fds[0]);
            if (dup2(fds[1], STDOUT_FILENO) < 0) _exit(126);
            close(fds[1]);
        }
        if (tool_json && !out && dup2(STDERR_FILENO, STDOUT_FILENO) < 0) _exit(126);
        setenv("LC_ALL", "C", 1);
        execv(argv[0], (char *const *)argv);
        perror(argv[0]);
        _exit(127);
    }
    int failed = 0, status = 0;
    if (out) {
        close(fds[1]);
        size_t used = 0;
        for (;;) {
            ssize_t n = read(fds[0], out + used, size - used);
            if (n < 0 && errno == EINTR) continue;
            if (n <= 0) { failed = n < 0; break; }
            used += (size_t)n;
            if (used == size) { failed = 1; break; }
        }
        if (!failed) out[used] = 0;
        close(fds[0]);
    }
    if (pid < 0) return -1;
    while (waitpid(pid, &status, 0) < 0) if (errno != EINTR) return -1;
    return failed || !WIFEXITED(status) ? -1 : WEXITSTATUS(status);
}

// Pin reads to a regular file. Reject symlinks in any path component.
int release_open(const char *path, int self) {
    int fd = safe_open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0) return -1;
    struct stat file, running;
    if (fstat(fd, &file) || !S_ISREG(file.st_mode) ||
        (self && (stat("/proc/self/exe", &running) ||
                  file.st_dev != running.st_dev || file.st_ino != running.st_ino))) {
        close(fd);
        return -1;
    }
    return fd;
}

int release_present(const char *path) {
    struct stat st;
    return !lstat(path, &st) || errno != ENOENT;
}

// gpgv must authenticate exactly the inventory bytes the caller will parse.
int release_snapshot(const char *data, size_t size) {
    int fd = memfd_create("tempest-inventory", MFD_ALLOW_SEALING);
    if (fd < 0) return -1;
    if (write(fd, data, size) != (ssize_t)size ||
        fcntl(fd, F_ADD_SEALS, F_SEAL_WRITE | F_SEAL_SHRINK | F_SEAL_GROW | F_SEAL_SEAL)) {
        close(fd);
        return -1;
    }
    return fd;
}
