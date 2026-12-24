#define _POSIX_C_SOURCE 200809L

#include <alsa/asoundlib.h>
#include <alsa/pcm_external.h>
#include <stdio.h>

SND_PCM_PLUGIN_DEFINE_FUNC(testpw) {
    (void)name;
    (void)root;
    (void)conf;
    FILE *f = fopen("/save/alsa_plugin_marker.txt", "w");
    if (f) {
        fputs("opened_from_rt1_alsa_plugin\n", f);
        fclose(f);
    }
    return snd_pcm_open(pcmp, "null", stream, mode);
}

SND_PCM_PLUGIN_SYMBOL(testpw);
