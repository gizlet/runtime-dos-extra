#define _POSIX_C_SOURCE 200809L

#include <dlfcn.h>
#include <stdbool.h>
#include <stdio.h>

struct retro_system_info {
    const char *library_name;
    const char *library_version;
    const char *valid_extensions;
    bool need_fullpath;
    bool block_extract;
};

typedef unsigned (*retro_api_version_fn)(void);
typedef void (*retro_get_system_info_fn)(struct retro_system_info *);

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: core_probe <libretro_core.so> [...]\n");
        return 2;
    }
    for (int i = 1; i < argc; i++) {
        const char *path = argv[i];
        dlerror();
        void *handle = dlopen(path, RTLD_NOW);
        if (!handle) {
            fprintf(stderr, "FAIL dlopen(%s): %s\n", path, dlerror());
            return 1;
        }
        retro_api_version_fn api_fn = (retro_api_version_fn)dlsym(handle, "retro_api_version");
        retro_get_system_info_fn info_fn = (retro_get_system_info_fn)dlsym(handle, "retro_get_system_info");
        if (!api_fn || !info_fn) {
            fprintf(stderr, "FAIL missing libretro symbols in %s\n", path);
            dlclose(handle);
            return 1;
        }
        unsigned api = api_fn();
        struct retro_system_info info = {0};
        info_fn(&info);
        if (api != 1 || !info.library_name || !info.library_name[0]) {
            fprintf(stderr, "FAIL invalid system info in %s (api=%u, name=%s)\n",
                    path, api, info.library_name ? info.library_name : "(null)");
            dlclose(handle);
            return 1;
        }
        printf("OK %s: api=%u name=%s version=%s exts=%s\n",
               path, api, info.library_name,
               info.library_version ? info.library_version : "",
               info.valid_extensions ? info.valid_extensions : "");
        dlclose(handle);
    }
    return 0;
}
