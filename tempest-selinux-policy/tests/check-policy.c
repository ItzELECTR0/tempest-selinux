// Exercise the linked policy offline. libsepol evaluates MCS constraints as
// well as type enforcement, which a search for allow rules alone cannot do.
#include <sepol/policydb/services.h>
#include <sepol/policydb/conditional.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void check(int status, const char *what)
{
    if (status < 0) {
        fprintf(stderr, "Policy check failed: %s\n", what);
        exit(EXIT_FAILURE);
    }
}

static sepol_security_id_t sid(const char *context)
{
    sepol_security_id_t id;
    check(sepol_context_to_sid(context, strlen(context) + 1, &id), context);
    return id;
}

static sepol_security_class_t class_id(const char *name)
{
    sepol_security_class_t id;
    check(sepol_string_to_security_class(name, &id), name);
    return id;
}

static void expect(int allowed, const char *source, const char *target,
                   const char *class, const char *permission)
{
    sepol_security_class_t cls = class_id(class);
    sepol_access_vector_t bit;
    struct sepol_av_decision decision;
    check(sepol_string_to_av_perm(cls, permission, &bit), permission);
    check(sepol_compute_av(sid(source), sid(target), cls, bit, &decision), permission);
    if (!!(decision.allowed & bit) != allowed) {
        fprintf(stderr, "Expected %s %s -> %s:%s %s\n",
                allowed ? "allow" : "deny", source, target, class, permission);
        exit(EXIT_FAILURE);
    }
}

static policydb_t policy;

// Change only the policy image loaded in this test process.
static void toggle(const char *name, int state)
{
    cond_bool_datum_t *b = hashtab_search(policy.p_bools.table, name);
    if (!b || b->state == state) {
        fprintf(stderr, "Missing boolean or unexpected state for %s\n", name);
        exit(EXIT_FAILURE);
    }
    b->state = state;
    check(evaluate_conds(&policy), name);
}

static void transition(const char *from, const char *entry, const char *to)
{
    sepol_security_id_t result;
    check(sepol_transition_sid(sid(from), sid(entry), class_id("process"), &result), entry);
    if (result != sid(to)) {
        fprintf(stderr, "Expected %s via %s to enter %s\n", from, entry, to);
        exit(EXIT_FAILURE);
    }
    expect(1, from, entry, "file", "execute");
    expect(1, from, to, "process", "transition");
    expect(1, to, entry, "file", "entrypoint");
}

static void polkit_password_check(void)
{
    const char *agent = "system_u:system_r:policykit_auth_t:s0";
    const char *checker = "system_u:system_r:chkpwd_t:s0";
    const char *entry = "system_u:object_r:chkpwd_exec_t:s0";

    transition(agent, entry, checker);
    expect(1, agent, checker, "process2", "nnp_transition");
    expect(0, agent, checker, "process2", "nosuid_transition");
    expect(0, agent, entry, "file", "execute_no_trans");
    expect(0, agent, agent, "capability", "net_admin");
    expect(0, "system_u:system_r:policykit_t:s0", checker, "process2", "nnp_transition");
}

static void desktop_and_admin(const char *user)
{
    const char *sessions = "system_u:object_r:systemd_sessions_runtime_t:s0";
    const char *drm = "system_u:object_r:dri_device_t:s0";
    const char *sudoer = "user_u:user_r:user_sudo_t:s0";
    const char *admin = "user_u:user_r:tempest_admin_t:s0";
    const char *manage = "user_u:user_r:semanage_t:s0";
    const char *security = "system_u:object_r:security_t:s0";
    const char *state = "system_u:object_r:tempest_profile_state_t:s0";
    const char *bin = "system_u:object_r:bin_t:s0";
    const char *shell = "system_u:object_r:shell_exec_t:s0";
    expect(1, user, sessions, "dir", "search");
    expect(1, user, sessions, "file", "open");
    expect(1, user, sessions, "file", "read");
    expect(0, user, sessions, "file", "write");
    expect(1, user, drm, "chr_file", "open");
    expect(1, user, drm, "chr_file", "ioctl");
    expect(1, user, drm, "chr_file", "map");
    expect(0, user, "system_u:object_r:device_t:s0", "chr_file", "write");
    toggle("tempest_user_wayland", 0);
    expect(0, user, sessions, "file", "read");
    expect(0, user, drm, "chr_file", "map");
    toggle("tempest_user_wayland", 1);

    transition(user, "system_u:object_r:sudo_exec_t:s0", sudoer);
    transition(sudoer, bin, user);
    transition(sudoer, shell, user);
    expect(0, sudoer, admin, "process", "transition");
    expect(0, sudoer, manage, "process", "transition");
    toggle("tempest_user_admin", 1);
    transition(sudoer, bin, admin);
    transition(sudoer, shell, admin);
    transition(sudoer, "system_u:object_r:systemd_journalctl_exec_t:s0", admin);
    transition(sudoer, "system_u:object_r:semanage_exec_t:s0", manage);
    transition(admin, "system_u:object_r:semanage_exec_t:s0", manage);
    transition(admin, "system_u:object_r:setfiles_exec_t:s0", "user_u:user_r:setfiles_t:s0");
    expect(1, admin, security, "security", "setenforce");
    expect(1, admin, "user_u:object_r:tempest_profile_state_t:s0", "file", "create");
    expect(1, admin, state, "file", "unlink");
    expect(0, admin, "system_u:object_r:var_lib_t:s0", "file", "write");
    expect(0, sudoer, security, "security", "setenforce");
    expect(0, user, security, "security", "setenforce");
    expect(0, user, security, "security", "setbool");
    expect(0, user, admin, "process", "transition");
    expect(0, user, admin, "process", "ptrace");
    expect(0, user, manage, "process", "transition");
    expect(0, user, state, "file", "read");
    expect(0, user, user, "capability", "setgid");
    expect(0, user, user, "capability", "net_admin");
    toggle("tempest_user_admin", 0);
    transition(sudoer, bin, user);
}

static void container_gpu(const char *container)
{
    const char *gpu = "system_u:object_r:xserver_misc_device_t:s0";
    const char *drm = "system_u:object_r:dri_device_t:s0";
    const char *other = "system_u:object_r:xserver_misc_device_t:s0:c3,c4";
    const char *permissions[] = {"getattr", "open", "read", "write", "ioctl", "map"};

    expect(0, container, gpu, "chr_file", "open");
    toggle("container_use_dri", 1);
    expect(1, container, drm, "chr_file", "open");
    expect(0, container, gpu, "chr_file", "open");
    toggle("container_use_dri", 0);

    toggle("tempest_container_gpu", 1);
    for (size_t i = 0; i < sizeof permissions / sizeof *permissions; i++) {
        expect(1, container, gpu, "chr_file", permissions[i]);
        expect(0, container, drm, "chr_file", permissions[i]);
        expect(0, container, "system_u:object_r:device_t:s0", "chr_file", permissions[i]);
    }
    expect(0, container, gpu, "chr_file", "create");
    expect(0, container, gpu, "chr_file", "setattr");
    expect(0, container, other, "chr_file", "open");
    expect(0, container, other, "chr_file", "ioctl");
    expect(0, container, other, "chr_file", "map");
    expect(0, container, "system_u:object_r:container_file_t:s0:c3,c4", "file", "read");
    // Optional driver probes must not expose host shared memory or VM settings.
    expect(0, container, "unconfined_u:object_r:user_tmpfs_t:s0", "file", "read");
    expect(0, container, "system_u:object_r:sysctl_vm_t:s0", "file", "read");
    expect(0, "system_u:system_r:container_init_t:s0:c1,c2", gpu, "chr_file", "open");
    toggle("tempest_container_gpu", 0);
    for (size_t i = 0; i < sizeof permissions / sizeof *permissions; i++)
        expect(0, container, gpu, "chr_file", permissions[i]);
}

static void confined_podman(void)
{
    const char *shell = "tempest_podman_u:user_r:user_t:s0-s0:c0.c1023";
    const char *manager = "tempest_podman_u:user_r:user_systemd_t:s0-s0:c0.c1023";
    const char *broker = "tempest_podman_u:user_r:user_dbusd_t:s0-s0:c0.c1023";
    const char *engine = "tempest_podman_u:user_r:podman_user_t:s0-s0:c0.c1023";
    const char *monitor = "tempest_podman_u:user_r:podman_user_conmon_t:s0";
    const char *runtime = "tempest_podman_u:user_r:podman_user_t:s0";
    const char *container = "tempest_podman_u:user_r:container_t:s0:c1,c2";
    const char *podman = "system_u:object_r:podman_exec_t:s0";

    expect(0, shell, engine, "process", "transition");
    expect(0, manager, engine, "process", "transition");
    toggle("tempest_user_podman", 1);
    container_gpu(container);
    transition(shell, podman, engine);
    transition(manager, podman, engine);
    transition(engine, "system_u:object_r:conmon_exec_t:s0", monitor);
    transition(monitor, "system_u:object_r:container_engine_exec_t:s0", runtime);
    expect(1, engine, "system_u:object_r:urandom_device_t:s0", "chr_file", "read");
    expect(1, monitor, shell, "fifo_file", "write");
    expect(0, monitor, shell, "fifo_file", "open");
    expect(0, shell, monitor, "process", "transition");
    expect(1, engine, broker, "unix_stream_socket", "connectto");
    expect(1, engine, manager, "dbus", "send_msg");
    expect(1, manager, engine, "dbus", "send_msg");
    const char *config[] = {"system_u:object_r:container_config_t:s0",
                            "tempest_podman_u:object_r:container_conf_home_t:s0"};
    for (size_t i = 0; i < 2; i++) {
        expect(1, manager, config[i], "dir", "search");
        expect(1, manager, config[i], "dir", "getattr");
        expect(0, manager, config[i], "file", "read");
    }
    expect(1, runtime, runtime, "process", "setexec");
    expect(1, runtime, container, "process", "transition");
    expect(1, container, monitor, "fd", "use");
    expect(1, container, monitor, "fifo_file", "getattr");
    expect(0, shell, container, "process", "transition");
    expect(0, shell, container, "process", "ptrace");
    expect(0, shell, shell, "process", "execmem");
    expect(0, shell, shell, "cap_userns", "sys_ptrace");
    expect(0, shell, "system_u:system_r:podman_t:s0", "process", "transition");
    const char *permissions[] = {"read", "write"};
    for (size_t i = 0; i < 2; i++) {
        expect(1, container, monitor, "fifo_file", permissions[i]);
        expect(1, container, "system_u:object_r:container_file_t:s0:c1,c2", "file", permissions[i]);
        expect(0, container, "system_u:object_r:container_file_t:s0:c3,c4", "file", permissions[i]);
        expect(0, container, "tempest_podman_u:object_r:user_home_t:s0", "file", permissions[i]);
    }
    toggle("tempest_user_podman", 0);
    expect(0, manager, engine, "process", "transition");
}

int main(int argc, char **argv)
{
    if (argc != 2)
        return EXIT_FAILURE;
    FILE *f = fopen(argv[1], "rb");
    if (!f || fseek(f, 0, SEEK_END))
        return EXIT_FAILURE;
    long size = ftell(f);
    rewind(f);
    void *data = size > 0 ? malloc(size) : NULL;
    if (!data || fread(data, 1, size, f) != (size_t)size)
        return EXIT_FAILURE;
    fclose(f);
    sidtab_t sids;
    check(policydb_init(&policy), "initialize policy");
    check(policydb_from_image(NULL, data, size, &policy), "load test policy");
    check(policydb_load_isids(&policy, &sids), "load initial contexts");
    check(sepol_set_policydb(&policy), "select test policy");
    check(sepol_set_sidtab(&sids), "select test contexts");
    free(data);

    const char *desktop = "unconfined_u:unconfined_r:unconfined_t:s0-s0:c0.c1023";
    const char *user = "user_u:user_r:user_t:s0";
    polkit_password_check();
    desktop_and_admin(user);
    expect(1, desktop, desktop, "process", "execmem");
    expect(1, desktop, desktop, "io_uring", "allowed");
    expect(0, desktop, desktop, "process", "execstack");
    expect(0, desktop, desktop, "process", "execheap");
    expect(0, desktop, desktop, "io_uring", "override_creds");
    expect(0, desktop, desktop, "io_uring", "sqpoll");
    expect(0, user, user, "process", "execmem");

    const char *jit = "user_u:object_r:user_tmpfs_t:s0";
    expect(1, user, jit, "file", "execute");
    expect(0, user, jit, "file", "execmod");
    expect(0, user, jit, "file", "execute_no_trans");
    expect(1, "tempest_podman_u:user_r:user_t:s0-s0:c0.c1023",
           "tempest_podman_u:object_r:user_tmpfs_t:s0", "file", "execute");
    toggle("tempest_user_tmpfs_execute", 0);
    expect(0, user, jit, "file", "execute");
    toggle("tempest_user_tmpfs_execute", 1);

    const char *manager = "user_u:user_r:user_systemd_t:s0";
    const char *broker = "user_u:user_r:user_dbusd_t:s0";
    expect(1, broker, manager, "system", "status");
    expect(0, broker, manager, "system", "stop");
    expect(1, manager, "user_u:object_r:pipewire_runtime_t:s0", "sock_file", "unlink");
    expect(1, "system_u:system_r:local_login_t:s0", user, "process", "transition");
    expect(1, "system_u:system_r:xdm_t:s0", user, "process", "transition");
    expect(1, user, "system_u:object_r:xsession_exec_t:s0", "file", "entrypoint");

    // Login via PAM sets an explicit context. A generic library must never
    // become a login entrypoint, even with unconfined SSH enabled.
    const char *sshd = "system_u:system_r:sshd_t:s0";
    const char *login_shell = "system_u:object_r:shell_exec_t:s0";
    const char *admin = "sysadm_u:sysadm_r:sysadm_t:s0";
    expect(1, sshd, user, "process", "transition");
    expect(0, sshd, desktop, "process", "transition");
    toggle("tempest_ssh_unconfined", 1);
    expect(1, sshd, desktop, "process", "transition");
    expect(1, sshd, login_shell, "file", "execute");
    expect(1, desktop, login_shell, "file", "entrypoint");
    expect(0, desktop, "system_u:object_r:lib_t:s0", "file", "entrypoint");
    expect(0, sshd, admin, "process", "transition");
    toggle("tempest_ssh_unconfined", 0);

    const char *kmod = "unconfined_u:unconfined_r:kmod_t:s0-s0:c0.c1023";
    const char *work = "unconfined_u:object_r:tempest_mkinitcpio_tmp_t:s0";
    const char *modules = "unconfined_u:object_r:tempest_mkinitcpio_modules_t:s0";
    expect(1, kmod, work, "dir", "search");
    expect(1, kmod, work, "lnk_file", "read");
    expect(0, kmod, work, "file", "write");
    expect(1, kmod, modules, "file", "map");
    expect(1, kmod, modules, "file", "create");
    expect(0, kmod, modules, "file", "execute");
    expect(0, kmod, "unconfined_u:object_r:user_tmp_t:s0", "dir", "search");
    expect(0, kmod, "unconfined_u:object_r:user_tmp_t:s0", "file", "write");
    toggle("tempest_mkinitcpio", 0);
    expect(0, kmod, modules, "file", "create");
    toggle("tempest_mkinitcpio", 1);
    expect(0, user, user, "io_uring", "allowed");

    const char *steam = "unconfined_u:object_r:tempest_steam_runtime_t:s0";
    const char *graphics = "unconfined_u:object_r:tempest_proton_graphics_t:s0";
    const char *loader = "unconfined_u:object_r:tempest_wine_loader_t:s0";
    const char *wine = "unconfined_u:unconfined_r:wine_t:s0-s0:c0.c1023";
    const char *memfd = "unconfined_u:object_r:user_tmpfs_t:s0";
    transition(desktop, loader, wine);
    expect(0, "system_u:system_r:acpid_t:s0", loader, "file", "execute");
    expect(1, desktop, wine, "process2", "nnp_transition");
    expect(1, desktop, wine, "process2", "nosuid_transition");
    expect(0, user, wine, "process", "transition");
    expect(1, wine, memfd, "file", "execmod");
    expect(1, wine, "unconfined_u:object_r:user_home_t:s0", "file", "execmod");
    expect(1, wine, "unconfined_u:object_r:xdg_data_t:s0", "file", "execmod");
    expect(0, desktop, memfd, "file", "execmod");
    toggle("tempest_wine_loaders", 0);
    expect(0, wine, loader, "file", "entrypoint");
    sepol_security_id_t disabled;
    check(sepol_transition_sid(sid(desktop), sid(loader), class_id("process"), &disabled),
          "disabled loader transition");
    if (disabled != sid(desktop))
        return EXIT_FAILURE;
    expect(0, desktop, wine, "process2", "nnp_transition");
    expect(0, desktop, wine, "process2", "nosuid_transition");
    transition(desktop, "system_u:object_r:wine_exec_t:s0", wine);
    toggle("tempest_wine_loaders", 1);
    expect(1, desktop, steam, "file", "execmod");
    expect(1, desktop, graphics, "file", "execmod");
    expect(0, desktop, "unconfined_u:object_r:tempest_proton_system_t:s0", "file", "execmod");
    expect(0, desktop, "unconfined_u:object_r:xdg_data_t:s0", "file", "execmod");
    expect(0, desktop, "unconfined_u:object_r:user_home_t:s0", "file", "execmod");
    expect(0, user, steam, "file", "execmod");
    expect(0, user, graphics, "file", "execmod");
    toggle("tempest_steam_execmod", 0);
    expect(0, desktop, steam, "file", "execmod");
    expect(0, desktop, graphics, "file", "execmod");
    toggle("tempest_steam_execmod", 1);

    const char *generator = "system_u:system_r:systemd_generator_t:s0";
    const char *limits = "system_u:object_r:sysctl_fs_t:s0";
    expect(1, generator, generator, "process", "setrlimit");
    expect(1, generator, limits, "file", "read");
    expect(0, generator, limits, "file", "write");

    // A generic device label must not substitute for the NVIDIA device type.
    const char *gpu = "system_u:object_r:xserver_misc_device_t:s0";
    const char *generic = "system_u:object_r:device_t:s0";
    const char *clients[] = {user, "user_u:user_r:user_wm_t:s0"};
    for (size_t i = 0; i < 2; i++) {
        expect(1, clients[i], gpu, "chr_file", "open");
        expect(1, clients[i], gpu, "chr_file", "ioctl");
        expect(1, clients[i], gpu, "chr_file", "map");
        expect(0, clients[i], generic, "chr_file", "open");
    }

    const char *monitor = "unconfined_u:unconfined_r:unconfined_t:s0";
    const char *container = "unconfined_u:unconfined_r:container_t:s0:c1,c2";
    const char *conmon = "system_u:object_r:conmon_exec_t:s0";
    container_gpu(container);
    sepol_security_id_t result;
    check(sepol_transition_sid(sid(desktop), sid(conmon),
                               class_id("process"), &result), "conmon transition");
    if (result != sid(monitor)) {
        fprintf(stderr, "Expected conmon to run at %s\n", monitor);
        return EXIT_FAILURE;
    }
    // A range-only change still changes the SID and requires an entry point.
    expect(1, desktop, conmon, "file", "execute");
    expect(1, desktop, monitor, "process", "transition");
    expect(1, monitor, conmon, "file", "entrypoint");
    expect(1, monitor, container, "process", "transition");
    expect(1, container, monitor, "fd", "use");
    expect(1, container, monitor, "fifo_file", "ioctl");
    expect(0, container, monitor, "fifo_file", "open");
    const char *permissions[] = {"read", "write"};
    for (size_t i = 0; i < 2; i++) {
        const char *perm = permissions[i];
        expect(1, container, monitor, "fifo_file", perm);
        expect(0, container, desktop, "fifo_file", perm);
        expect(1, container, "system_u:object_r:container_file_t:s0:c1,c2", "file", perm);
        expect(0, container, "system_u:object_r:container_file_t:s0:c3,c4", "file", perm);
        expect(0, container, "unconfined_u:object_r:user_home_t:s0", "file", perm);
    }
    expect(1, "system_u:system_r:syslogd_t:s0", "system_u:object_r:systemd_unit_t:s0",
           "lnk_file", "read");
    expect(0, "system_u:system_r:syslogd_t:s0", "system_u:object_r:systemd_unit_t:s0",
           "file", "write");
    expect(0, container, monitor, "fifo_file", "getattr");
    toggle("tempest_container_stdio_getattr", 1);
    expect(1, container, monitor, "fifo_file", "getattr");
    expect(1, container, desktop, "fifo_file", "getattr");
    expect(0, container, desktop, "fifo_file", "read");
    expect(0, container, monitor, "fifo_file", "open");
    expect(0, container, monitor, "fifo_file", "append");
    expect(0, container, monitor, "fifo_file", "lock");
    toggle("tempest_container_stdio", 0);
    expect(0, container, monitor, "fifo_file", "getattr");
    confined_podman();
    sepol_sidtab_destroy(&sids);
    policydb_destroy(&policy);
    puts("TEMPEST policy checks passed.");
    return EXIT_SUCCESS;
}
