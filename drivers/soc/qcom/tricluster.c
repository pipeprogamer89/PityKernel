// SPDX-License-Identifier: GPL-2.0
/*
 * PityKernel: tri-cluster CPU API for SM8150.
 *
 * Exposes the LITTLE / big / Prime cpumasks discovered from cpufreq policies
 * and can optionally pin critical IRQ threads and selected kthreads to the
 * fast (big + Prime) clusters.
 *
 * Nodes (under /sys/kernel/tricluster/):
 *   little, big, prime  - read-only cpumasks for each cluster
 *   affinity            - 0/1, apply fast-cluster affinity when set to 1
 *   version             - driver version
 */
#define pr_fmt(fmt) "tricluster: " fmt

#include <linux/cpu.h>
#include <linux/cpufreq.h>
#include <linux/init.h>
#include <linux/kobject.h>
#include <linux/sched.h>
#include <linux/sched/task.h>
#include <linux/sched/signal.h>
#include <linux/string.h>
#include <linux/sysfs.h>

#define TRICLUSTER_VERSION "1.0"

static struct kobject *tricluster_kobj;
static struct cpumask little_mask, big_mask, prime_mask;

static void __init tricluster_discover(void)
{
	struct cpufreq_policy *pols[NR_CPUS], *p;
	int n = 0, i, j;

	cpumask_clear(&little_mask);
	cpumask_clear(&big_mask);
	cpumask_clear(&prime_mask);

	/* Collect the unique cpufreq policies (one per cluster) */
	for_each_online_cpu(i) {
		p = cpufreq_cpu_get(i);
		if (!p)
			continue;
		for (j = 0; j < n; j++)
			if (pols[j] == p)
				break;
		if (j == n)
			pols[n++] = p;
		else
			cpufreq_cpu_put(p);
	}

	/* Sort the policies by maximum frequency (little -> prime) */
	for (i = 0; i < n - 1; i++)
		for (j = i + 1; j < n; j++)
			if (pols[j]->cpuinfo.max_freq <
			    pols[i]->cpuinfo.max_freq) {
				p = pols[i];
				pols[i] = pols[j];
				pols[j] = p;
			}

	if (n >= 1)
		cpumask_copy(&little_mask, pols[0]->related_cpus);
	if (n == 2)
		cpumask_copy(&big_mask, pols[1]->related_cpus);
	else if (n >= 3)
		cpumask_copy(&big_mask, pols[1]->related_cpus);
	if (n >= 3)
		cpumask_copy(&prime_mask, pols[n - 1]->related_cpus);

	for (i = 0; i < n; i++)
		cpufreq_cpu_put(pols[i]);

	/* Fall back to a sane split if cpufreq isn't available yet */
	if (cpumask_empty(&little_mask)) {
		for_each_online_cpu(i) {
			if (i < 4)
				cpumask_set_cpu(i, &little_mask);
			else if (i < 7)
				cpumask_set_cpu(i, &big_mask);
			else
				cpumask_set_cpu(i, &prime_mask);
		}
	}

	pr_info("little=%*pbl big=%*pbl prime=%*pbl\n",
		cpumask_pr_args(&little_mask), cpumask_pr_args(&big_mask),
		cpumask_pr_args(&prime_mask));
}

static bool tricluster_fast_name(const char *comm)
{
	return !strncmp(comm, "irq/", 4) ||
	       !strncmp(comm, "kgsl", 4) ||
	       !strncmp(comm, "msm_drm", 7) ||
	       !strncmp(comm, "mdss", 4) ||
	       !strncmp(comm, "binder", 6) ||
	       !strncmp(comm, "surfaceflinger", 14) ||
	       !strncmp(comm, "HwBinder", 8);
}

static void tricluster_apply_affinity(void)
{
	struct task_struct *p, *t;
	struct cpumask fast;

	cpumask_or(&fast, &big_mask, &prime_mask);
	if (cpumask_empty(&fast))
		cpumask_copy(&fast, cpu_online_mask);

	rcu_read_lock();
	for_each_process(p) {
		if (!p->signal)
			continue;
		for_each_thread(p, t) {
			if (t->flags & PF_KTHREAD) {
				if (!tricluster_fast_name(t->comm))
					continue;
			} else {
				/* Only retarget renderer/binder user threads */
				if (!tricluster_fast_name(t->comm))
					continue;
			}
			set_cpus_allowed_ptr(t, &fast);
		}
	}
	rcu_read_unlock();

	pr_info("fast-cluster affinity applied to critical threads\n");
}

static ssize_t little_show(struct kobject *kobj, struct kobj_attribute *attr,
			   char *buf)
{
	return cpumap_print_to_pagebuf(true, buf, &little_mask);
}

static ssize_t big_show(struct kobject *kobj, struct kobj_attribute *attr,
			char *buf)
{
	return cpumap_print_to_pagebuf(true, buf, &big_mask);
}

static ssize_t prime_show(struct kobject *kobj, struct kobj_attribute *attr,
			  char *buf)
{
	return cpumap_print_to_pagebuf(true, buf, &prime_mask);
}

static ssize_t affinity_store(struct kobject *kobj, struct kobj_attribute *attr,
			      const char *buf, size_t count)
{
	unsigned int val;

	if (sscanf(buf, "%u", &val) != 1)
		return -EINVAL;

	if (val)
		tricluster_apply_affinity();

	return count;
}

static ssize_t version_show(struct kobject *kobj, struct kobj_attribute *attr,
			    char *buf)
{
	return sprintf(buf, "%s\n", TRICLUSTER_VERSION);
}

static struct kobj_attribute little_attr = __ATTR_RO(little);
static struct kobj_attribute big_attr = __ATTR_RO(big);
static struct kobj_attribute prime_attr = __ATTR_RO(prime);
static struct kobj_attribute affinity_attr =
	__ATTR(affinity, 0200, NULL, affinity_store);
static struct kobj_attribute version_attr = __ATTR_RO(version);

static struct attribute *tricluster_attrs[] = {
	&little_attr.attr,
	&big_attr.attr,
	&prime_attr.attr,
	&affinity_attr.attr,
	&version_attr.attr,
	NULL
};

static struct attribute_group tricluster_attr_group = {
	.attrs = tricluster_attrs,
};

static int __init tricluster_init(void)
{
	int ret;

	tricluster_kobj = kobject_create_and_add("tricluster", kernel_kobj);
	if (!tricluster_kobj)
		return -ENOMEM;

	ret = sysfs_create_group(tricluster_kobj, &tricluster_attr_group);
	if (ret) {
		kobject_put(tricluster_kobj);
		return ret;
	}

	tricluster_discover();
	pr_info("driver %s loaded\n", TRICLUSTER_VERSION);
	return 0;
}
late_initcall(tricluster_init);
