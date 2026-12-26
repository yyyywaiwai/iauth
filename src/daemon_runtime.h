// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <stddef.h>
#include <stdint.h>
#include <unistd.h>

// XNU bsd/sys/kern_memorystatus.h: command 6 sets both fatal task limits in MiB.
// Per-job JetsamProperties are ignored by vphone's iOS 27 launchd.
extern "C" int memorystatus_control(uint32_t, int32_t, uint32_t, void*, size_t);

static inline int idroid_set_memory_limit_mb(uint32_t limit_mb) {
  return memorystatus_control(6, getpid(), limit_mb, nullptr, 0);
}
