#define _GNU_SOURCE
#include <json-c/json.h>
#include <selinux/selinux.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

extern int active_boolean(const char *);

struct setting { const char *name, *title, *description; };
static const struct setting catalog[] = {
    {"tempest_user_admin", "Admin access", "Give authorized sudo and doas commands from confined logins control over services, SELinux policy and enforcement. Includes helpers and non-root commands."},
    {"tempest_user_wayland", "Wayland support", "Allow confined applications to read logind session records and use DRM graphics devices. Turning this off can prevent desktop login."},
    {"tempest_user_tmpfs_execute", "PowerShell and .NET", "Allow executable mappings of user memory-backed files. Turning this off can break PowerShell logins."},
    {"tempest_ssh_unconfined", "Remote shell access", "Let SSH start shells for accounts mapped to the unconfined profile."},
    {"tempest_user_podman", "Rootless Podman", "Enable the container workflow for confined Podman logins. The login also needs its MCS category range."},
    {"tempest_container_gpu", "Container GPU access", "Let all container_t workloads use exposed NVIDIA devices and other devices with the same label, including /dev/kfd. DRM render nodes use container_use_dri."},
    {"tempest_container_stdio", "Container streams", "Allow containers to use inherited pipes from an unconfined monitor."},
    {"tempest_container_stdio_getattr", "Container pipe metadata", "Allow inspection of inherited pipe metadata when container streams are enabled."},
    {"tempest_steam_execmod", "Steam and Proton", "Allow modified executable mappings for labeled Steam and Proton runtime files."},
    {"tempest_wine_loaders", "Wine loaders", "Run labeled Wine and Proton loaders in the Wine domain."},
    {"tempest_mkinitcpio", "Initramfs builds", "Let depmod index kernel modules in labeled mkinitcpio work directories."},
    {"tempest_xdm_execmem", "Display manager memory", "Allow executable memory in the display manager domain for the SDDM helper."},
    {"tempest_unconfined_execmem", "Just-in-time compilation", "Allow executable memory for JIT runtimes in unconfined sessions."},
    {"tempest_unconfined_io_uring", "Asynchronous I/O", "Allow unconfined applications to create io_uring instances."},
};

static const struct setting *lookup(const char *name) {
    for (size_t i = 0; i < sizeof catalog / sizeof *catalog; i++)
        if (!strcmp(catalog[i].name, name) || !strcmp(catalog[i].name + 8, name)) return &catalog[i];
    return NULL;
}

const char *boolean_name(const char *input) {
    const struct setting *entry = lookup(input);
    return entry ? entry->name : input;
}

static const char *value(int n) {
    return n == 1 ? "on" : n == 0 ? "off" : n == -2 ? "missing" : "unreadable";
}

extern int invoke(const char *const *, char *, size_t);

static json_object *saved_values(void) {
    const char *args[] = {"/usr/lib/tempest/read-booleans", NULL};
    char result[262144];
    if (invoke(args, result, sizeof result)) return NULL;
    json_object *map = json_tokener_parse(result);
    if (!json_object_is_type(map, json_type_object)) {
        json_object_put(map);
        return NULL;
    }
    json_object_object_foreach(map, key, item) {
        (void)key;
        if (!json_object_is_type(item, json_type_int) ||
            (json_object_get_int(item) != 0 && json_object_get_int(item) != 1)) {
            json_object_put(map);
            return NULL;
        }
    }
    return map;
}

static int saved(json_object *map, const char *key) {
    json_object *item;
    if (!map) return -1;
    return json_object_object_get_ex(map, key, &item) ? json_object_get_int(item) : -2;
}

int saved_boolean(const char *key) {
    json_object *map = saved_values();
    int result = saved(map, key);
    json_object_put(map);
    return result;
}

static void field(json_object *obj, const char *key, const char *text) {
    json_object_object_add(obj, key, json_object_new_string(text));
}

static int row(json_object *rows, json_object *store, const char *key) {
    const struct setting *entry = lookup(key);
    if (entry && strcmp(entry->name, key)) entry = NULL;
    int live = active_boolean(key);
    const char *title = entry ? entry->title : "System boolean";
    const char *persist = store ? value(saved(store, key)) : "unknown";
    if (rows) {
        json_object *item = json_object_new_object();
        field(item, "name", key);
        field(item, "title", title);
        field(item, "description", entry ? entry->description : "System-wide SELinux boolean. Check the policy documentation before changing it.");
        field(item, "active", value(live));
        field(item, "saved", persist);
        json_object_array_add(rows, item);
    } else {
        printf("%-31s %-11s ", title, value(live));
        if (store) printf("%-11s ", persist);
        printf("%s\n", key);
    }
    return live == -2;
}

static const char *mode(int n) {
    return n == 1 ? "enforcing" : n == 0 ? "permissive" : n == -1 ? "disabled" : "unknown";
}

static int compare(const void *a, const void *b) {
    return strcmp(*(const char *const *)a, *(const char *const *)b);
}

int list_settings(int json, int all, int read_saved, const char *only) {
    json_object *store = read_saved ? saved_values() : NULL;
    if (read_saved && !store) return -1;
    json_object *doc = NULL, *rows = NULL;
    if (json) {
        doc = json_object_new_object();
        rows = json_object_new_array();
        int config, enabled = is_selinux_enabled(), live = security_getenforce();
        char *type = NULL, *context = NULL;
        json_object_object_add(doc, "schema", json_object_new_int(1));
        json_object_object_add(doc, "tools", json_object_new_int(1));
        json_object_object_add(doc, "watchService", json_object_new_int(1));
        field(doc, "mode", enabled == 0 ? "disabled" : live < 0 ? "unknown" : mode(live));
        field(doc, "configured", selinux_getenforcemode(&config) ? "unknown" : mode(config));
        field(doc, "store", selinux_getpolicytype(&type) ? "unknown" : type);
        field(doc, "context", getcon_raw(&context) < 0 ? "unknown" : context);
        free(type);
        freecon(context);
        json_object_object_add(doc, "saved", json_object_new_boolean(read_saved));
        json_object_object_add(doc, "booleans", rows);
    } else {
        puts("\nPolicy booleans\n---------------");
        printf("%-31s %-11s %s%s\n", "Setting", "Active", store ? "Saved       " : "", "Policy name");
    }
    int missing = 0;
    if (only) {
        row(rows, store, only);
    } else {
        size_t count = sizeof catalog / sizeof *catalog;
        for (size_t i = 0; i < count; i++) missing += row(rows, store, catalog[i].name);
        if (!json && missing) fprintf(stderr, "%s\n", missing == (int)count ?
            "No TEMPEST settings found in the running policy." :
            "Some settings are missing. Check the package log and preview recovery with setempest policy sync --dry-run.");
    }
    int failed = 0;
    if (all) {
        char **names = NULL;
        int n = 0;
        if (security_get_boolean_names(&names, &n) == 0) {
            qsort(names, n, sizeof *names, compare);
            for (int i = 0; i < n; i++) {
                const struct setting *entry = lookup(names[i]);
                if (!entry || strcmp(names[i], entry->name)) row(rows, store, names[i]);
                free(names[i]);
            }
            free(names);
        } else failed = 1;
    }
    if (json) {
        json_object_object_add(doc, "complete", json_object_new_boolean(!failed));
        puts(json_object_to_json_string_ext(doc, JSON_C_TO_STRING_PLAIN));
        json_object_put(doc);
    }
    json_object_put(store);
    return ferror(stdout) ? -2 : failed;
}
