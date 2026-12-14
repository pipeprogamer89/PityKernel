/* SPDX-License-Identifier: GPL-2.0 */
#ifndef _LINUX_DYN_FSYNC_H
#define _LINUX_DYN_FSYNC_H

#ifdef CONFIG_DYNAMIC_FSYNC
extern bool dyn_fsync_active;
#else
#define dyn_fsync_active false
#endif

#endif /* _LINUX_DYN_FSYNC_H */
