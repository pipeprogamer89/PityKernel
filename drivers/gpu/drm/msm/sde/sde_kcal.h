/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * Copyright (c) 2026 PityKernel
 *
 * KCAL display calibration support for SDE based panels.
 *
 * The values are programmed through the DSPP PCC (picture color
 * correction) block, which expects S3.15 fixed point coefficients
 * (0x8000 == 1.0).
 */

#ifndef _SDE_KCAL_H_
#define _SDE_KCAL_H_

struct sde_crtc;

/**
 * sde_kcal_active() - is there a non identity calibration active?
 *
 * Returns true when the user configured a calibration that changes the
 * output and therefore needs to be programmed on every commit.
 */
bool sde_kcal_active(void);

/**
 * sde_kcal_apply() - program the calibration into the DSPP blocks
 * @sde_crtc: crtc owning the layer mixers
 *
 * Must be called from the commit path with the crtc CP lock held.
 * Returns true when the PCC block was programmed.
 */
bool sde_kcal_apply(struct sde_crtc *sde_crtc);

int sde_kcal_init(void);
void sde_kcal_exit(void);

#endif /* _SDE_KCAL_H_ */
