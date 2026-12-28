#pragma once
#include <stdint.h>

extern "C" {
// One zero-initialized editor per UI thread. Inputs are borrowed UTF-8 C strings.
// Copied arguments belong to the editor until the next successful plan.
struct Editor {
    char args[12][4096];
    uint32_t count;
    bool admin, review, pending;
};
bool tempest_plan(Editor *, const char *action, const char *name, const char *choice,
                  const char *live, const char *saved, bool option, bool preview);
bool tempest_start(Editor *, bool approve);
void tempest_finish(Editor *, bool success);
}
