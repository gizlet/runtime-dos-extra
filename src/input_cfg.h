#ifndef GIZLET_RETROARCH_INPUT_CFG_H
#define GIZLET_RETROARCH_INPUT_CFG_H

#include <stdbool.h>
#include <stddef.h>

/* Default Gizlet v1 input payload matching gizlet/os/launcher/src/input_resolve.rs. */
extern const char GIZLET_DEFAULT_INPUT_SH[];

int resolve_gizlet_input_sh(char **out_buf, char *err, size_t err_cap);

int write_retroarch_input_cfg(const char *sh_text, const char *out_dir,
                              const char *browse_dir, char *err, size_t err_cap);

#endif
