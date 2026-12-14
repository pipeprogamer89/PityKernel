// SPDX-License-Identifier: GPL-2.0
/*
 * Dynamic Fsync (faux123 style) for PityKernel.
 *
 * When enabled, non-datasync fsync() calls are skipped so that writeback
 * happens asynchronously. It is DISABLED by default on purpose: the safe
 * behaviour is a normal, blocking fsync, which protects /data.
 */
#include <linux/init.h>
#include <linux/kobject.h>
#include <linux/module.h>
#include <linux/string.h>
#include <linux/sysfs.h>

bool dyn_fsync_active;
EXPORT_SYMBOL_GPL(dyn_fsync_active);

static struct kobject *dyn_fsync_kobj;

static ssize_t dyn_fsync_active_show(struct kobject *kobj,
				     struct kobj_attribute *attr, char *buf)
{
	return sprintf(buf, "%d\n", dyn_fsync_active ? 1 : 0);
}

static ssize_t dyn_fsync_active_store(struct kobject *kobj,
				      struct kobj_attribute *attr,
				      const char *buf, size_t count)
{
	unsigned int val;

	if (sscanf(buf, "%u", &val) != 1)
		return -EINVAL;

	dyn_fsync_active = !!val;
	return count;
}

static struct kobj_attribute dyn_fsync_active_attr =
	__ATTR(dyn_fsync_active, 0644, dyn_fsync_active_show,
	       dyn_fsync_active_store);

static struct attribute *dyn_fsync_attrs[] = {
	&dyn_fsync_active_attr.attr,
	NULL
};

static struct attribute_group dyn_fsync_attr_group = {
	.attrs = dyn_fsync_attrs,
};

static int __init dyn_fsync_init(void)
{
	int ret;

	/* Off by default so /data is always protected */
	dyn_fsync_active = false;

	dyn_fsync_kobj = kobject_create_and_add("dyn_fsync", kernel_kobj);
	if (!dyn_fsync_kobj)
		return -ENOMEM;

	ret = sysfs_create_group(dyn_fsync_kobj, &dyn_fsync_attr_group);
	if (ret) {
		kobject_put(dyn_fsync_kobj);
		return ret;
	}

	pr_info("dyn_fsync: initialised (disabled)\n");
	return 0;
}
late_initcall(dyn_fsync_init);
