#define _POSIX_C_SOURCE 200809L

#include <dlfcn.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>

struct retro_system_info {
    const char *library_name;
    const char *library_version;
    const char *valid_extensions;
    bool need_fullpath;
    bool block_extract;
};

typedef unsigned (*retro_api_version_fn)(void);
typedef void (*retro_get_system_info_fn)(struct retro_system_info *);

typedef int (*snd_pcm_open_fn)(void **pcmp, const char *name, int stream, int mode);
typedef int (*snd_pcm_close_fn)(void *pcm);
typedef const char *(*snd_strerror_fn)(int errnum);

static int probe_alsa_default(void) {
    dlerror();
    void *h = dlopen("libasound.so.2", RTLD_NOW);
    if (!h) {
        fprintf(stderr, "FAIL dlopen(libasound.so.2): %s\n", dlerror());
        return 1;
    }
    snd_pcm_open_fn pcm_open = (snd_pcm_open_fn)dlsym(h, "snd_pcm_open");
    snd_pcm_close_fn pcm_close = (snd_pcm_close_fn)dlsym(h, "snd_pcm_close");
    snd_strerror_fn pcm_strerror = (snd_strerror_fn)dlsym(h, "snd_strerror");
    if (!pcm_open || !pcm_close || !pcm_strerror) {
        fprintf(stderr, "FAIL missing libasound symbols\n");
        dlclose(h);
        return 1;
    }
    void *pcm = NULL;
    int rc = pcm_open(&pcm, "default", 0 /* SND_PCM_STREAM_PLAYBACK */, 1 /* SND_PCM_NONBLOCK */);
    if (rc < 0) {
        fprintf(stderr, "FAIL snd_pcm_open(default): %s (%d)\n", pcm_strerror(rc), rc);
        dlclose(h);
        return 1;
    }
    pcm_close(pcm);
    dlclose(h);
    puts("OK alsa default opened");
    return 0;
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: core_probe [--alsa-default | <libretro_core.so> ...]\n");
        return 2;
    }
    if (argc == 2 && strcmp(argv[1], "--alsa-default") == 0) {
        return probe_alsa_default();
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
