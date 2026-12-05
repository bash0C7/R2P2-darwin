#include <errno.h>
#include <mruby.h>

int
picorb_darwin_gethostuuid(uuid_t id, const struct timespec *wait)
{
  (void)id;
  (void)wait;
  errno = ENOTSUP;
  return -1;
}

void
mrb_hal_machine_darwin_gem_init(mrb_state *mrb)
{
}

void
mrb_hal_machine_darwin_gem_final(mrb_state *mrb)
{
}
