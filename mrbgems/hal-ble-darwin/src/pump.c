#include <stdint.h>
#include <stdbool.h>
#include "mruby.h"
#include "mruby/error.h"
#include "ble.h"
#include "ble_common.h"
#include "PicoBLEDarwin-Swift.h"
#include "picoruby-machine/include/hal.h"

#if !defined(MRB_USE_TASK_SCHEDULER)
#error "picoruby-ble on Darwin needs MRB_USE_TASK_SCHEDULER: the CoreBluetooth event pump rides the scheduler-service layer"
#endif

#define PUMP_EVT_MAX 512

static mrb_value
pump_body(mrb_state *mrb, void *ud)
{
  (void)mrb;
  (void)ud;
  static uint8_t buf[PUMP_EVT_MAX];
  for (;;) {
    int32_t n = pble_drain_one(buf, (int32_t)sizeof(buf));
    if (n <= 0) break;
    BLE_push_event(buf, (uint16_t)n);
  }
  if (pble_take_heartbeat()) BLE_heartbeat();
  return mrb_nil_value();
}

static void
pump_service(mrb_state *mrb, void *ud)
{
  (void)ud;
  mrb_bool error = FALSE;
  int ai = mrb_gc_arena_save(mrb);
  mrb_protect_error(mrb, pump_body, NULL, &error);
  mrb_gc_arena_restore(mrb, ai);
}

void
mrb_hal_ble_darwin_gem_init(mrb_state *mrb)
{
  picorb_scheduler_service_add(mrb, pump_service, NULL);
}

void
mrb_hal_ble_darwin_gem_final(mrb_state *mrb)
{
}
