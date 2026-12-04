#include <mruby.h>

#include "cyw43.h"

int
CYW43_arch_init_with_country(const uint8_t *country)
{
  (void)country;
  return 0;
}

void
CYW43_arch_deinit(void)
{
}

void
CYW43_GPIO_write(uint8_t pin, uint8_t val)
{
  (void)pin;
  (void)val;
}

uint8_t
CYW43_GPIO_read(uint8_t pin)
{
  (void)pin;
  return 0;
}

void
mrb_hal_cyw43_darwin_gem_init(mrb_state *mrb)
{
}

void
mrb_hal_cyw43_darwin_gem_final(mrb_state *mrb)
{
}
