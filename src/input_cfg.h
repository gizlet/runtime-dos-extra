#ifndef GIZLET_RETROARCH_INPUT_CFG_H
#define GIZLET_RETROARCH_INPUT_CFG_H

#include <stdbool.h>
#include <stddef.h>

/* Default Gizlet v1 input payload matching gizlet/os/launcher/src/input_resolve.rs. */
extern const char GIZLET_DEFAULT_INPUT_SH[];

int resolve_gizlet_input_sh(char **out_buf, char *err, size_t err_cap);

typedef struct {
    const char *browse_dir;
    const char *gizlet_lang;
    const char *osd_font_path;
} RetroArchLaunchOpts;

/*
 * Maps a Gizlet OS GIZLET_LANG locale tag (e.g. "zh-CN", "zh-TW", "en",
 * "ja", "ko", "ru") to RetroArch's `enum retro_language` integer ID.
 * Returns -1 when gizlet_lang is NULL or empty so callers omit user_language.
 */
int retroarch_lang_from_gizlet_env(const char *gizlet_lang);

int write_retroarch_input_cfg(const char *sh_text, const char *out_dir,
                              const RetroArchLaunchOpts *opts,
                              char *err, size_t err_cap);

#endif
