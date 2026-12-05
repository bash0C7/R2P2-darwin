#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "picoruby-machine/include/hal.h"

int
picorb_hal_write(int fd, const void *buf, int nbytes)
{
  return (int)write(fd == 2 ? STDERR_FILENO : STDOUT_FILENO, buf, nbytes);
}

void
picorb_enable_irq(void)
{
}

void
picorb_disable_irq(void)
{
}

void
picorb_hal_abort(const char *s)
{
  if (s) {
    picorb_hal_write(2, s, (int)strlen(s));
  }
  exit(1);
}
