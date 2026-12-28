#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <pwd.h>
#include <selinux/context.h>
#include <selinux/get_context_list.h>
#include <selinux/label.h>
#include <selinux/selinux.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <unistd.h>

static int allowed(const char *source, const char *target, const char *class, const char *perm) {
    security_class_t cls = string_to_security_class(class);
    access_vector_t bit = cls ? string_to_av_perm(cls, perm) : 0;
    struct av_decision av;
    if (bit && !security_compute_av_raw(source, target, cls, bit, &av) && (av.allowed & bit))
        return 1;
    fprintf(stderr, "Blocked or unknown under enforcement: %s -> %s:%s %s\n", source, target, class, perm);
    return 0;
}

static int transition(const char *user, const char *range, const char *from, const char *expected) {
    char *result = NULL;
    int ok = !get_default_context_with_level(user, range, from, &result) &&
        !strcmp(result, expected) && allowed(from, expected, "process", "transition");
    if (!ok) fprintf(stderr, "Login from %s resolves to %s, expected %s\n",
                     from, result ? result : "(unknown)", expected);
    freecon(result);
    return ok;
}

static int check_path(struct selabel_handle *h, const char *path, const char *desktop,
                      const char *perm, int repair) {
    struct stat st;
    char *actual = NULL, *expected = NULL;
    context_t current = NULL, target = NULL;
    int ok = 0;
    if (lstat(path, &st) || !(S_ISDIR(st.st_mode) || S_ISREG(st.st_mode)) ||
        getfilecon_raw(path, &actual) < 0 || selabel_lookup_raw(h, &expected, path, st.st_mode) ||
        !(current = context_new(actual)) || !(target = context_new(expected))) goto done;
    if (strcmp(context_type_get(current), context_type_get(target))) {
        fprintf(stderr, "%s has type %s, expected %s\n", path, context_type_get(current), context_type_get(target));
        // Repair only trusted system executables. Never walk or write a user's home.
        if (!repair || strncmp(path, "/usr/", 5) || !S_ISREG(st.st_mode) ||
            st.st_uid || st.st_nlink != 1 || (st.st_mode & 0022) ||
            context_type_set(current, context_type_get(target)) ||
            setfilecon_raw(path, context_str(current))) goto done;
        freecon(actual);
        actual = NULL;
        if (getfilecon_raw(path, &actual) < 0 || strcmp(actual, context_str(current))) goto done;
        fprintf(stderr, "Repaired system label on %s\n", path);
    }
    ok = !perm || allowed(desktop, actual, S_ISDIR(st.st_mode) ? "dir" : "file", perm);
done:
    if (!ok) fprintf(stderr, "Review %s and its policy default before switching.\n", path);
    if (current) context_free(current);
    if (target) context_free(target);
    freecon(actual);
    freecon(expected);
    return ok;
}

static int compositor_ready(struct selabel_handle *h, const char *desktop) {
    const char *session = "system_u:object_r:systemd_sessions_runtime_t:s0";
    const char *drm = "system_u:object_r:dri_device_t:s0";
    int ok = allowed(desktop, session, "dir", "search");
    ok &= allowed(desktop, session, "file", "open");
    ok &= allowed(desktop, session, "file", "read");
    if (!access("/run/systemd/sessions", F_OK))
        ok &= check_path(h, "/run/systemd/sessions", desktop, "search", 0);
    if (!access("/dev/dri", F_OK)) {
        const char *perms[] = {"open", "read", "write", "ioctl", "map"};
        for (size_t i = 0; i < sizeof(perms) / sizeof(*perms); ++i)
            ok &= allowed(desktop, drm, "chr_file", perms[i]);
    }
    if (!ok) fprintf(stderr, "Check tempest_user_wayland and the logind session labels before starting Hyprland.\n");
    return ok;
}

static int admin_ready(struct selabel_handle *h, const char *desktop) {
    if (security_get_boolean_active("tempest_user_admin") != 1) {
        fprintf(stderr, "Confined administration is off or unavailable. Keep a separate administrator login.\n");
        return 1;
    }
    int ok = 1, found = 0;
    const char *tools[] = {"/usr/bin/doas", "/usr/bin/sudo"};
    for (size_t i = 0; i < sizeof(tools) / sizeof(*tools); ++i) {
        if (access(tools[i], F_OK) && errno == ENOENT) continue;
        found = 1;
        ok &= check_path(h, tools[i], desktop, "execute", 0);
    }
    if (!found) fprintf(stderr, "Neither doas nor sudo is installed. Keep a separate administrator login.\n");
    if (!ok) fprintf(stderr, "Check the installed privilege tool labels with setempest policy sync --dry-run.\n");
    if (found && ok) fprintf(stderr, "Check doas or sudo authorization separately in the new session.\n");
    return ok;
}

int profile_ready(const char *login, const char *user, const char *range,
                  const char *desktop, const char *manager, int repair) {
    char *store = NULL;
    int ok = is_selinux_enabled() == 1 && !selinux_getpolicytype(&store) &&
        !strcmp(store, "tempest") && security_get_boolean_active("tempest_mkinitcpio") >= 0;
    free(store);
    if (!ok) {
        fprintf(stderr, "Check the configured and active TEMPEST policy.\n");
        return 0;
    }
    struct passwd *pw = getpwnam(login);
    char shell[PATH_MAX], home[PATH_MAX];
    if (!pw || !realpath(pw->pw_shell, shell) || !realpath(pw->pw_dir, home) ||
        access(shell, X_OK) || !strcmp(shell, "/usr/bin/false") || !strcmp(shell, "/usr/bin/nologin"))
        return 0;
    fprintf(stderr, "Checking %s and %s against the loaded policy.\n", shell, home);
    ok &= transition(user, range, "system_u:system_r:local_login_t:s0", desktop);
    ok &= transition(user, range, "system_u:system_r:init_t:s0", manager);
    struct selabel_handle *h = selabel_open(SELABEL_CTX_FILE, NULL, 0);
    if (!h) return 0;
    ok &= check_path(h, home, desktop, "search", 0);
    ok &= check_path(h, shell, desktop, "entrypoint", repair && !strcmp(shell, "/usr/lib/powershell/pwsh"));
    ok &= check_path(h, shell, desktop, "execute", 0);
    ok &= check_path(h, "/usr/bin/login", desktop, NULL, repair);
    ok &= check_path(h, "/usr/lib/systemd/systemd", desktop, NULL, repair);
    if (!strcmp(strrchr(shell, '/') + 1, "pwsh") && strcmp(user, "unconfined_u")) {
        char memfd[256];
        snprintf(memfd, sizeof(memfd), "%s:object_r:user_tmpfs_t:s0", user);
        if (!allowed(desktop, memfd, "file", "execute")) {
            fprintf(stderr, "PowerShell needs CoreCLR executable mappings. Check tempest_user_tmpfs_execute.\n");
            ok = 0;
        }
    }
    if (!access("/usr/bin/dbus-broker-launch", F_OK) && strcmp(user, "unconfined_u")) {
        char broker[256];
        snprintf(broker, sizeof(broker), "%s:user_r:user_dbusd_t:%s", user, range);
        ok &= allowed(broker, manager, "system", "status");
    }
    if (!access("/usr/bin/sddm", F_OK)) {
        ok &= transition(user, range, "system_u:system_r:xdm_t:s0", desktop);
        ok &= check_path(h, "/usr/bin/sddm", desktop, NULL, repair);
        ok &= check_path(h, "/usr/share/sddm/scripts/wayland-session", desktop, "entrypoint", repair);
        ok &= check_path(h, "/usr/share/sddm/scripts/Xsession", desktop, "entrypoint", repair);
    }
    if (!access("/usr/bin/Hyprland", F_OK)) {
        ok &= check_path(h, "/usr/bin/Hyprland", desktop, "execute", repair);
        if (strcmp(user, "unconfined_u")) ok &= compositor_ready(h, desktop);
    }
    if (strcmp(user, "unconfined_u")) ok &= admin_ready(h, desktop);
    if (!strcmp(user, "tempest_podman_u")) {
        ok &= check_path(h, "/usr/bin/podman", desktop, "execute", repair);
        ok &= check_path(h, "/usr/bin/conmon", desktop, NULL, repair);
    }
    selabel_close(h);
    return ok;
}

int profile_effective(const char *login, const char *user, const char *range) {
    char *name = NULL, *level = NULL;
    int ok = !getseuserbyname(login, &name, &level) && name && level &&
        !strcmp(user, name) && !strcmp(range, level);
    free(name);
    free(level);
    return ok;
}

static const char state_dir[] = "/var/lib/tempest";

int profile_lock(int create) {
    if (create && mkdir(state_dir, 0700) && errno != EEXIST) return -1;
    int dir = open(state_dir, O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC | O_RDONLY);
    if (!create && dir < 0 && errno == ENOENT) return -2;
    struct stat st;
    if (dir < 0 || fstat(dir, &st) || st.st_uid || (st.st_mode & 0077) || flock(dir, LOCK_EX)) {
        if (dir >= 0) close(dir);
        return -1;
    }
    return dir;
}

int profile_save(int dir, const char *data) {
    int fd = openat(dir, "pending", O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
    if (fd < 0) return -1;
    size_t n = strlen(data);
    int failed = write(fd, data, n) != (ssize_t)n || fsync(fd);
    if (close(fd) || failed || fsync(dir)) {
        unlinkat(dir, "pending", 0);
        return -1;
    }
    return 0;
}

int profile_read(int dir, char *data, size_t size) {
    if (dir == -2) return 0;
    int fd = openat(dir, "pending", O_RDONLY | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return errno == ENOENT ? 0 : -1;
    struct stat st;
    int ok = !fstat(fd, &st) && S_ISREG(st.st_mode) && !st.st_uid && !(st.st_mode & 0077) &&
        st.st_size > 0 && (size_t)st.st_size < size && read(fd, data, size) == st.st_size;
    close(fd);
    if (!ok || memchr(data, 0, st.st_size)) return -1;
    data[st.st_size] = 0;
    return 1;
}

int profile_clear(int dir) {
    return unlinkat(dir, "pending", 0) || fsync(dir);
}
