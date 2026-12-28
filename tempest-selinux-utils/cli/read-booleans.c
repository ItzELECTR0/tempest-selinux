#include <json-c/json.h>
#include <semanage/semanage.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static json_object *saved_values(void) {
    semanage_handle_t *h = semanage_handle_create();
    if (!h) return NULL;
    json_object *map = NULL;
    semanage_bool_t **list = NULL;
    unsigned count = 0;
    if (semanage_connect(h) >= 0 && semanage_bool_list(h, &list, &count) >= 0) {
        map = json_object_new_object();
        for (unsigned i = 0; i < count; i++) {
            json_object_object_add(map, semanage_bool_get_name(list[i]),
                                   json_object_new_int(semanage_bool_get_value(list[i])));
            semanage_bool_free(list[i]);
        }
        free(list);
    }
    semanage_disconnect(h);
    semanage_handle_destroy(h);
    return map;
}

int main(int argc, char **argv) {
    (void)argv;
    if (getuid() != 0 || argc != 1) return 1;
    json_object *values = saved_values();
    if (!values) return 1;
    int failed = puts(json_object_to_json_string_ext(values, JSON_C_TO_STRING_PLAIN)) < 0 || fflush(stdout);
    json_object_put(values);
    return failed;
}
