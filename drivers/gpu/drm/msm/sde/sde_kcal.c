// SPDX-License-Identifier: GPL-2.0-only
/*
 * Copyright (c) 2026 PityKernel
 *
 * KCAL display calibration for Qualcomm SDE (msm-4.14).
 *
 * There is no dedicated hardware block for "KCAL", so the correction is
 * folded into a single 3x3 matrix that is pushed through the DSPP PCC
 * (picture color correction) block on every commit.  The PCC coefficients
 * are S3.15 fixed point values, where 0x8000 represents 1.0, which makes
 * an identity matrix a no-op for the panel.
 *
 * Two interfaces are exported on purpose:
 *
 * 1) /sys/class/kcal/<attr>  (extended range, PityKernel native)
 *      red green blue   0..2047, 256 == neutral
 *      sat val con      0..511,  255 == neutral
 *      Aliases: saturation, value, contrast.
 *
 * 2) /sys/devices/platform/kcal_ctrl.0/<attr>  (classic KCAL layout)
 *    This is the path Franco Kernel Manager / EXKM / SmartPack probe for,
 *    so the sliders show up without any extra userspace helper.  The scale
 *    is the traditional one: 0..255 with 255 == neutral.
 *      kcal           "R G B" in a single line
 *      kcal_sat       saturation
 *      kcal_val       value / brightness
 *      kcal_cont      contrast
 *      kcal_min       accepted, unused (some managers write it)
 *      kcal_enable    1 == apply the calibration, 0 == identity
 */

#define pr_fmt(fmt) "sde_kcal: " fmt

#include <linux/device.h>
#include <linux/kernel.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/platform_device.h>
#include <linux/slab.h>
#include <linux/string.h>
#include <linux/sysfs.h>
#include <uapi/drm/msm_drm_pp.h>

#include "sde_crtc.h"
#include "sde_hw_dspp.h"
#include "sde_hw_lm.h"
#include "sde_hw_mdss.h"
#include "sde_kcal.h"

#define KCAL_Q16_ONE		0x10000
#define KCAL_Q15_ONE		0x8000
#define KCAL_PCC_MASK		0x3FFFF

/* ITU-R BT.601 luma weights in Q16 */
#define KCAL_LUMA_R		19595
#define KCAL_LUMA_G		38470
#define KCAL_LUMA_B		7471

struct sde_kcal_state {
	u32 red;
	u32 green;
	u32 blue;
	u32 sat;
	u32 val;
	u32 con;
	u32 enable;
};

static DEFINE_MUTEX(kcal_lock);
static struct sde_kcal_state kcal_cfg = {
	.red = 256,
	.green = 256,
	.blue = 256,
	.sat = 255,
	.val = 255,
	.con = 255,
	.enable = 1,
};

static struct class *kcal_class;
static struct device *kcal_dev;
static struct platform_device *kcal_pdev;

static inline s32 kcal_q16_mul(s32 a, s32 b)
{
	return (s32)(((s64)a * (s64)b) >> 16);
}

/* Convert a Q16 value into the S3.15 encoding used by the DSPP PCC block */
static inline u32 kcal_to_s3_15(s32 q16)
{
	s32 v = q16 >> 1;	/* Q16 -> Q15 */

	v = clamp_t(s32, v, -0x20000, 0x1FFFF);

	return (u32)v & KCAL_PCC_MASK;
}

static bool kcal_identity(void)
{
	return !kcal_cfg.enable ||
		(kcal_cfg.red == 256 && kcal_cfg.green == 256 &&
		 kcal_cfg.blue == 256 && kcal_cfg.sat == 255 &&
		 kcal_cfg.val == 255 && kcal_cfg.con == 255);
}

bool sde_kcal_active(void)
{
	bool active;

	mutex_lock(&kcal_lock);
	active = !kcal_identity();
	mutex_unlock(&kcal_lock);

	return active;
}

static void kcal_build_pcc(struct drm_msm_pcc *pcc,
		const struct sde_kcal_state *st)
{
	s32 gain_r, gain_g, gain_b, sat, val, con;
	s32 is, m[3][3], gv_r, gv_g, gv_b;
	int j;

	/* gains: value/256 in Q16 */
	gain_r = (s32)st->red << 8;
	gain_g = (s32)st->green << 8;
	gain_b = (s32)st->blue << 8;

	sat = (s32)((st->sat * KCAL_Q16_ONE) / 255);
	val = (s32)((st->val * KCAL_Q16_ONE) / 255);
	con = (s32)((st->con * KCAL_Q16_ONE) / 255);

	/* Saturation matrix around the BT.601 luma axis */
	is = KCAL_Q16_ONE - sat;
	m[0][0] = kcal_q16_mul(KCAL_LUMA_R, is) + sat;	/* R -> R */
	m[0][1] = kcal_q16_mul(KCAL_LUMA_G, is);	/* G -> R */
	m[0][2] = kcal_q16_mul(KCAL_LUMA_B, is);	/* B -> R */
	m[1][0] = kcal_q16_mul(KCAL_LUMA_R, is);	/* R -> G */
	m[1][1] = kcal_q16_mul(KCAL_LUMA_G, is) + sat;	/* G -> G */
	m[1][2] = kcal_q16_mul(KCAL_LUMA_B, is);	/* B -> G */
	m[2][0] = kcal_q16_mul(KCAL_LUMA_R, is);	/* R -> B */
	m[2][1] = kcal_q16_mul(KCAL_LUMA_G, is);	/* G -> B */
	m[2][2] = kcal_q16_mul(KCAL_LUMA_B, is) + sat;	/* B -> B */

	/* Contrast and brightness act as a global multiplier, then the
	 * per channel gain is applied on the row of the channel it feeds.
	 */
	gv_r = kcal_q16_mul(kcal_q16_mul(con, val), gain_r);
	gv_g = kcal_q16_mul(kcal_q16_mul(con, val), gain_g);
	gv_b = kcal_q16_mul(kcal_q16_mul(con, val), gain_b);

	for (j = 0; j < 3; j++) {
		m[0][j] = kcal_q16_mul(m[0][j], gv_r);
		m[1][j] = kcal_q16_mul(m[1][j], gv_g);
		m[2][j] = kcal_q16_mul(m[2][j], gv_b);
	}

	memset(pcc, 0, sizeof(*pcc));

	pcc->r.r = kcal_to_s3_15(m[0][0]);
	pcc->r.g = kcal_to_s3_15(m[0][1]);
	pcc->r.b = kcal_to_s3_15(m[0][2]);

	pcc->g.r = kcal_to_s3_15(m[1][0]);
	pcc->g.g = kcal_to_s3_15(m[1][1]);
	pcc->g.b = kcal_to_s3_15(m[1][2]);

	pcc->b.r = kcal_to_s3_15(m[2][0]);
	pcc->b.g = kcal_to_s3_15(m[2][1]);
	pcc->b.b = kcal_to_s3_15(m[2][2]);
}

bool sde_kcal_apply(struct sde_crtc *sde_crtc)
{
	struct sde_hw_cp_cfg hw_cfg;
	struct drm_msm_pcc pcc;
	struct sde_kcal_state st;
	bool applied = false;
	u32 i;

	if (!sde_crtc)
		return false;

	mutex_lock(&kcal_lock);
	if (kcal_identity()) {
		mutex_unlock(&kcal_lock);
		return false;
	}
	st = kcal_cfg;
	mutex_unlock(&kcal_lock);

	kcal_build_pcc(&pcc, &st);

	memset(&hw_cfg, 0, sizeof(hw_cfg));
	hw_cfg.payload = &pcc;
	hw_cfg.len = sizeof(pcc);
	hw_cfg.last_feature = 0;
	hw_cfg.num_of_mixers = sde_crtc->num_mixers;

	for (i = 0; i < sde_crtc->num_mixers; i++) {
		struct sde_hw_dspp *hw_dspp = sde_crtc->mixers[i].hw_dspp;

		if (!hw_dspp || !hw_dspp->ops.setup_pcc)
			continue;

		hw_cfg.ctl = sde_crtc->mixers[i].hw_ctl;
		hw_cfg.mixer_info = sde_crtc->mixers[i].hw_lm;
		if (sde_crtc->mixers[i].hw_lm) {
			hw_cfg.displayh = sde_crtc->num_mixers *
				sde_crtc->mixers[i].hw_lm->cfg.out_width;
			hw_cfg.displayv = sde_crtc->mixers[i].hw_lm->cfg.out_height;
		}

		hw_dspp->ops.setup_pcc(hw_dspp, &hw_cfg);
		applied = true;
	}

	return applied;
}

#define KCAL_ATTR(_name, _field, _max)					\
static ssize_t _name##_show(struct device *dev,				\
		struct device_attribute *attr, char *buf)		\
{									\
	ssize_t ret;							\
	mutex_lock(&kcal_lock);						\
	ret = scnprintf(buf, PAGE_SIZE, "%u\n", kcal_cfg._field);	\
	mutex_unlock(&kcal_lock);					\
	return ret;							\
}									\
static ssize_t _name##_store(struct device *dev,			\
		struct device_attribute *attr, const char *buf, size_t count) \
{									\
	int val, ret;							\
	ret = kstrtoint(buf, 0, &val);					\
	if (ret)							\
		return ret;						\
	val = clamp_val(val, 0, _max);					\
	mutex_lock(&kcal_lock);						\
	kcal_cfg._field = val;						\
	mutex_unlock(&kcal_lock);					\
	return count;							\
}									\
static DEVICE_ATTR_RW(_name)

KCAL_ATTR(red, red, 2047);
KCAL_ATTR(green, green, 2047);
KCAL_ATTR(blue, blue, 2047);
KCAL_ATTR(sat, sat, 511);
KCAL_ATTR(saturation, sat, 511);
KCAL_ATTR(val, val, 511);
KCAL_ATTR(value, val, 511);
KCAL_ATTR(con, con, 511);
KCAL_ATTR(contrast, con, 511);

static struct attribute *kcal_attrs[] = {
	&dev_attr_red.attr,
	&dev_attr_green.attr,
	&dev_attr_blue.attr,
	&dev_attr_sat.attr,
	&dev_attr_saturation.attr,
	&dev_attr_val.attr,
	&dev_attr_value.attr,
	&dev_attr_con.attr,
	&dev_attr_contrast.attr,
	NULL,
};

static struct attribute_group kcal_attr_group = {
	.attrs = kcal_attrs,
};

/*
 * Classic KCAL interface for kernel managers (FKM / EXKM / SmartPack).
 * 0..255 scale, 255 == neutral.  The internal state keeps the extended
 * 0..2047 scale (256 == neutral) for the per channel gains, so the values
 * are converted here.
 */
static u32 fkm_to_gain(u32 v)
{
	return (min_t(u32, v, 255) * 256 + 127) / 255;
}

static u32 gain_to_fkm(u32 v)
{
	return min_t(u32, (min_t(u32, v, 2047) * 255 + 128) / 256, 255);
}

static ssize_t kcal_fkm_show(struct device *dev,
		struct device_attribute *attr, char *buf)
{
	ssize_t ret;

	mutex_lock(&kcal_lock);
	ret = scnprintf(buf, PAGE_SIZE, "%u %u %u\n",
			gain_to_fkm(kcal_cfg.red),
			gain_to_fkm(kcal_cfg.green),
			gain_to_fkm(kcal_cfg.blue));
	mutex_unlock(&kcal_lock);

	return ret;
}

static ssize_t kcal_fkm_store(struct device *dev,
		struct device_attribute *attr, const char *buf, size_t count)
{
	unsigned int r, g, b;

	if (sscanf(buf, "%u %u %u", &r, &g, &b) != 3)
		return -EINVAL;

	mutex_lock(&kcal_lock);
	kcal_cfg.red = fkm_to_gain(r);
	kcal_cfg.green = fkm_to_gain(g);
	kcal_cfg.blue = fkm_to_gain(b);
	mutex_unlock(&kcal_lock);

	return count;
}
static DEVICE_ATTR(kcal, 0644, kcal_fkm_show, kcal_fkm_store);

#define KCAL_FKM_U8(_name, _field)					\
static ssize_t _name##_show(struct device *dev,				\
		struct device_attribute *attr, char *buf)		\
{									\
	ssize_t ret;							\
	mutex_lock(&kcal_lock);						\
	ret = scnprintf(buf, PAGE_SIZE, "%u\n",			\
			min_t(u32, kcal_cfg._field, 255));		\
	mutex_unlock(&kcal_lock);					\
	return ret;							\
}									\
static ssize_t _name##_store(struct device *dev,			\
		struct device_attribute *attr, const char *buf, size_t count) \
{									\
	int val, ret;							\
	ret = kstrtoint(buf, 0, &val);					\
	if (ret)							\
		return ret;						\
	mutex_lock(&kcal_lock);						\
	kcal_cfg._field = clamp_val(val, 0, 255);			\
	mutex_unlock(&kcal_lock);					\
	return count;							\
}									\
static DEVICE_ATTR(_name, 0644, _name##_show, _name##_store)

KCAL_FKM_U8(kcal_sat, sat);
KCAL_FKM_U8(kcal_val, val);
KCAL_FKM_U8(kcal_cont, con);

/* Present for compatibility: some managers write it, nothing to do here. */
static ssize_t kcal_min_show(struct device *dev,
		struct device_attribute *attr, char *buf)
{
	return scnprintf(buf, PAGE_SIZE, "0\n");
}

static ssize_t kcal_min_store(struct device *dev,
		struct device_attribute *attr, const char *buf, size_t count)
{
	return count;
}
static DEVICE_ATTR(kcal_min, 0644, kcal_min_show, kcal_min_store);

static ssize_t kcal_enable_show(struct device *dev,
		struct device_attribute *attr, char *buf)
{
	ssize_t ret;

	mutex_lock(&kcal_lock);
	ret = scnprintf(buf, PAGE_SIZE, "%u\n", kcal_cfg.enable ? 1 : 0);
	mutex_unlock(&kcal_lock);

	return ret;
}

static ssize_t kcal_enable_store(struct device *dev,
		struct device_attribute *attr, const char *buf, size_t count)
{
	int val, ret;

	ret = kstrtoint(buf, 0, &val);
	if (ret)
		return ret;

	mutex_lock(&kcal_lock);
	kcal_cfg.enable = val ? 1 : 0;
	mutex_unlock(&kcal_lock);

	return count;
}
static DEVICE_ATTR(kcal_enable, 0644, kcal_enable_show, kcal_enable_store);

static struct attribute *kcal_fkm_attrs[] = {
	&dev_attr_kcal.attr,
	&dev_attr_kcal_sat.attr,
	&dev_attr_kcal_val.attr,
	&dev_attr_kcal_cont.attr,
	&dev_attr_kcal_min.attr,
	&dev_attr_kcal_enable.attr,
	NULL,
};

static struct attribute_group kcal_fkm_group = {
	.attrs = kcal_fkm_attrs,
};

int sde_kcal_init(void)
{
	int ret;

	kcal_class = class_create(THIS_MODULE, "kcal");
	if (IS_ERR(kcal_class)) {
		ret = PTR_ERR(kcal_class);
		kcal_class = NULL;
		pr_err("failed to create class: %d\n", ret);
		return ret;
	}

	kcal_dev = device_create(kcal_class, NULL, 0, NULL, "kcal");
	if (IS_ERR(kcal_dev)) {
		ret = PTR_ERR(kcal_dev);
		kcal_dev = NULL;
		class_destroy(kcal_class);
		kcal_class = NULL;
		pr_err("failed to create device: %d\n", ret);
		return ret;
	}

	ret = sysfs_create_group(&kcal_dev->kobj, &kcal_attr_group);
	if (ret) {
		device_destroy(kcal_class, 0);
		kcal_dev = NULL;
		class_destroy(kcal_class);
		kcal_class = NULL;
		pr_err("failed to create sysfs group: %d\n", ret);
		return ret;
	}

	/* Classic /sys/devices/platform/kcal_ctrl.0/ interface */
	kcal_pdev = platform_device_register_simple("kcal_ctrl", 0, NULL, 0);
	if (IS_ERR(kcal_pdev)) {
		ret = PTR_ERR(kcal_pdev);
		kcal_pdev = NULL;
		pr_err("failed to register kcal_ctrl pdev: %d\n", ret);
	} else {
		ret = sysfs_create_group(&kcal_pdev->dev.kobj, &kcal_fkm_group);
		if (ret) {
			pr_err("failed to create kcal_ctrl group: %d\n", ret);
			platform_device_unregister(kcal_pdev);
			kcal_pdev = NULL;
		}
	}

	pr_info("KCAL interface ready (/sys/class/kcal, kcal_ctrl.0)\n");

	return 0;
}

void sde_kcal_exit(void)
{
	if (kcal_pdev) {
		sysfs_remove_group(&kcal_pdev->dev.kobj, &kcal_fkm_group);
		platform_device_unregister(kcal_pdev);
		kcal_pdev = NULL;
	}

	if (!kcal_class)
		return;

	if (kcal_dev)
		sysfs_remove_group(&kcal_dev->kobj, &kcal_attr_group);

	device_destroy(kcal_class, 0);
	kcal_dev = NULL;
	class_destroy(kcal_class);
	kcal_class = NULL;
}

static int __init sde_kcal_module_init(void)
{
	return sde_kcal_init();
}
late_initcall(sde_kcal_module_init);
