/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * Secure non-pixel context bank: the gen1 (vpu2) encoder firmware on SM8350
 * reaches its persist buffer through the secure non-pixel stream ID, even in
 * non-secure sessions.
 */

#ifndef __IRIS_NON_PIXEL_H__
#define __IRIS_NON_PIXEL_H__

#include <linux/types.h>

struct iris_core;
struct iris_buffer;

void iris_non_pixel_init(struct iris_core *core);
void iris_non_pixel_deinit(struct iris_core *core);
bool iris_non_pixel_wants(struct iris_core *core, struct iris_buffer *buf, bool encoder);
int iris_non_pixel_alloc(struct iris_core *core, struct iris_buffer *buf);
void iris_non_pixel_free(struct iris_core *core, struct iris_buffer *buf);

#endif
