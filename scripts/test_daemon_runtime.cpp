// SPDX-License-Identifier: GPL-3.0-or-later
#include "../src/daemon_runtime.h"
#include <cassert>
#include <cerrno>
#include <initializer_list>

static uint32_t want_limit;
static int result;
extern "C" int memorystatus_control(uint32_t command, int32_t pid, uint32_t flags,
                                    void* buffer, size_t size) {
  assert(command == 6 && pid == getpid() && flags == want_limit);
  assert(buffer == nullptr && size == 0);
  errno = EPERM;
  return result;
}

int main() {
  for (uint32_t limit : {64u, 256u}) {
    want_limit = limit;
    result = 0;
    assert(idroid_set_memory_limit_mb(limit) == 0);
    result = -1;
    assert(idroid_set_memory_limit_mb(limit) == -1 && errno == EPERM);
  }
}
