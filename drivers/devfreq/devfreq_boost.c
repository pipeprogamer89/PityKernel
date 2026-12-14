// SPDX-License-Identifier: GPL-2.0
/*
 * Copyright (C) 2018-2021 Sultan Alsawaf <sultan@kerneltoast.com>.
 *
 * PityKernel: devfreq input boost for SM8150 (4.14 CAF).
 *
 * The original driver (kerneltoast) boosts the CPU<->DDR devbw device. On
 * this platform the devbw nodes run the "performance" governor and are
 * effectively always at max, so the boost is applied to the GPU devfreq
 * device instead, where the msm-adreno-tz governor reacts to min_freq.
 */

#define pr_fmt(fmt) "devfreq_boost: " fmt

#include <linux/module.h>
#include <linux/moduleparam.h>
#include <linux/devfreq_boost.h>
#include <linux/input.h>
#include <linux/msm_drm_notify.h>
#include <linux/slab.h>
#include <linux/workqueue.h>

enum {
	SCREEN_OFF,
	INPUT_BOOST,
};

struct boost_dev {
	struct devfreq *df;
	struct delayed_work boost_work;
	struct delayed_work unboost_work;
	unsigned long boost_freq;
	unsigned long state;
};

static unsigned int boost_freq = CONFIG_DEVFREQ_GPU_BOOST_FREQ;
module_param(boost_freq, uint, 0644);
MODULE_PARM_DESC(boost_freq, "GPU frequency floor in Hz during an input boost");

static unsigned int boost_ms = CONFIG_DEVFREQ_INPUT_BOOST_DURATION_MS;
module_param(boost_ms, uint, 0644);
MODULE_PARM_DESC(boost_ms, "Input boost duration in milliseconds");

static struct boost_dev boost_dev_g;
static struct notifier_block msm_drm_notif;

static void devfreq_boost_set(struct boost_dev *b, unsigned long freq)
{
	struct devfreq *df = READ_ONCE(b->df);

	if (!df)
		return;

	mutex_lock(&df->lock);
	df->min_freq = freq;
	update_devfreq(df);
	mutex_unlock(&df->lock);
}

static void devfreq_boost_work(struct work_struct *work)
{
	struct boost_dev *b = container_of(to_delayed_work(work),
					   struct boost_dev, boost_work);

	if (test_bit(SCREEN_OFF, &b->state))
		return;

	devfreq_boost_set(b, b->boost_freq);
}

static void devfreq_unboost_work(struct work_struct *work)
{
	struct boost_dev *b = container_of(to_delayed_work(work),
					   struct boost_dev, unboost_work);

	clear_bit(INPUT_BOOST, &b->state);
	devfreq_boost_set(b, 0);
}

void devfreq_boost_kick(enum df_device device)
{
	struct boost_dev *b = &boost_dev_g;

	if (!READ_ONCE(b->df) || test_bit(SCREEN_OFF, &b->state))
		return;

	set_bit(INPUT_BOOST, &b->state);
	schedule_delayed_work(&b->boost_work, 0);
	mod_delayed_work(system_unbound_wq, &b->unboost_work,
			 msecs_to_jiffies(READ_ONCE(boost_ms)));
}

void devfreq_boost_kick_max(enum df_device device, unsigned int duration_ms)
{
	devfreq_boost_kick(device);
}

void devfreq_register_boost_device(enum df_device device, struct devfreq *df)
{
	struct boost_dev *b = &boost_dev_g;

	if (device != DEVFREQ_GPU)
		return;

	WRITE_ONCE(b->df, df);
}

static int msm_drm_notifier_cb(struct notifier_block *nb,
			       unsigned long action, void *data)
{
	struct boost_dev *b = &boost_dev_g;
	int *blank = ((struct msm_drm_notifier *)data)->data;

	if (action != MSM_DRM_EARLY_EVENT_BLANK)
		return NOTIFY_OK;

	/*
	 * This notifier runs in atomic context: only touch state and queue
	 * work.  The actual devfreq locking happens in the worker.
	 */
	if (*blank == MSM_DRM_BLANK_UNBLANK) {
		clear_bit(SCREEN_OFF, &b->state);
		devfreq_boost_kick(DEVFREQ_GPU);
	} else {
		set_bit(SCREEN_OFF, &b->state);
		clear_bit(INPUT_BOOST, &b->state);
		schedule_delayed_work(&b->unboost_work, 0);
	}

	return NOTIFY_OK;
}

static void devfreq_boost_input_event(struct input_handle *handle,
				      unsigned int type, unsigned int code,
				      int value)
{
	if (type == EV_ABS || type == EV_KEY)
		devfreq_boost_kick(DEVFREQ_GPU);
}

static int devfreq_boost_input_connect(struct input_handler *handler,
				       struct input_dev *dev,
				       const struct input_device_id *id)
{
	struct input_handle *handle;
	int ret;

	handle = kzalloc(sizeof(*handle), GFP_KERNEL);
	if (!handle)
		return -ENOMEM;

	handle->dev = dev;
	handle->handler = handler;
	handle->name = "devfreq_boost_handle";

	ret = input_register_handle(handle);
	if (ret)
		goto free_handle;

	ret = input_open_device(handle);
	if (ret)
		goto unregister_handle;

	return 0;

unregister_handle:
	input_unregister_handle(handle);
free_handle:
	kfree(handle);
	return ret;
}

static void devfreq_boost_input_disconnect(struct input_handle *handle)
{
	input_close_device(handle);
	input_unregister_handle(handle);
	kfree(handle);
}

static const struct input_device_id devfreq_boost_ids[] = {
	/* Multi-touch touchscreen */
	{
		.flags = INPUT_DEVICE_ID_MATCH_EVBIT |
			INPUT_DEVICE_ID_MATCH_ABSBIT,
		.evbit = { BIT_MASK(EV_ABS) },
		.absbit = { [BIT_WORD(ABS_MT_POSITION_X)] =
			BIT_MASK(ABS_MT_POSITION_X) |
			BIT_MASK(ABS_MT_POSITION_Y) }
	},
	/* Touchpad */
	{
		.flags = INPUT_DEVICE_ID_MATCH_KEYBIT |
			INPUT_DEVICE_ID_MATCH_ABSBIT,
		.keybit = { [BIT_WORD(BTN_TOUCH)] = BIT_MASK(BTN_TOUCH) },
		.absbit = { [BIT_WORD(ABS_X)] =
			BIT_MASK(ABS_X) | BIT_MASK(ABS_Y) }
	},
	{ }
};

static struct input_handler devfreq_boost_input_handler = {
	.event		= devfreq_boost_input_event,
	.connect	= devfreq_boost_input_connect,
	.disconnect	= devfreq_boost_input_disconnect,
	.name		= "devfreq_boost_handler",
	.id_table	= devfreq_boost_ids
};

static int __init devfreq_boost_init(void)
{
	struct boost_dev *b = &boost_dev_g;
	int ret;

	b->boost_freq = boost_freq;
	INIT_DELAYED_WORK(&b->boost_work, devfreq_boost_work);
	INIT_DELAYED_WORK(&b->unboost_work, devfreq_unboost_work);

	ret = input_register_handler(&devfreq_boost_input_handler);
	if (ret) {
		pr_err("Failed to register input handler, err: %d\n", ret);
		return ret;
	}

	msm_drm_notif.notifier_call = msm_drm_notifier_cb;
	msm_drm_notif.priority = INT_MAX;
	ret = msm_drm_register_client(&msm_drm_notif);
	if (ret) {
		pr_err("Failed to register msm_drm notifier, err: %d\n", ret);
		input_unregister_handler(&devfreq_boost_input_handler);
		return ret;
	}

	pr_info("GPU input boost at %u Hz for %u ms\n", boost_freq, boost_ms);
	return 0;
}
late_initcall(devfreq_boost_init);
