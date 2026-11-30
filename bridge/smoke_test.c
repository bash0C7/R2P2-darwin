#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include "picoruby_bridge.h"

static int check(const char *label, const char *src, const char *needle) {
  char *out = repl_eval(src);
  if (out == NULL) { printf("FAIL %s: NULL\n", label); return 1; }
  int ok = strstr(out, needle) != NULL;
  printf("%s %s: %s", ok ? "PASS" : "FAIL", label, out);
  if (!ok) printf("  (expected to contain: %s)\n", needle);
  free(out);
  return ok ? 0 : 1;
}

/* Regression test for the vm_call dispatch context: picoruby-ble waits on
 * Task::Queue#pop, which mruby-task's task_queue.c rejects on the root
 * context ("blocking pop can only be called from within a task"). vm_call
 * must therefore run the dispatch inside a task. A 50ms-timeout pop on an
 * empty queue parks and returns nil in task context; on the root context it
 * raises instead, so "pop:timeout" only appears when the dispatch ran in a
 * task. */
static int test_vm_call_blocking_pop(void) {
  const char *boot =
    "class Demo\n"
    "  def wait(a)\n"
    "    q = Task::Queue.new\n"
    "    v = q.pop(timeout_ms: 50)\n"
    "    if v == nil\n"
    "      print \"pop:timeout\"\n"
    "    else\n"
    "      print \"pop:got\"\n"
    "    end\n"
    "  end\n"
    "end\n"
    "App = Demo.new\n";
  void *vm = vm_open(boot);
  if (!vm) { printf("FAIL blocking_pop: vm_open returned NULL\n"); return 1; }
  char *out = vm_call(vm, "wait", "");
  int bad = (out == NULL) || (strstr(out, "pop:timeout") == NULL);
  printf("%s blocking_pop: wait -> %s\n", bad ? "FAIL" : "PASS", out ? out : "(null)");
  if (bad && out) printf("  (expected to contain: pop:timeout)\n");
  free(out);
  vm_close(vm);
  return bad;
}

/* Boot that raises before assigning App: vm_call must say so in one line
 * (not raise NameError per call — a periodic tick would spam a
 * backtrace every call; observed live in the virtual-peripheral example). */
static int test_vm_call_undefined_app(void) {
  const char *boot = "raise \"boot boom\"\nApp = 1\n";
  void *vm = vm_open(boot);
  if (!vm) { printf("FAIL undefined_app: vm_open returned NULL\n"); return 1; }
  char *out = vm_call(vm, "anything", "");
  int bad = (out == NULL) || (strstr(out, "vm_call: App is not defined") == NULL) ||
            (strstr(out, "NameError") != NULL);  /* the spam it replaces */
  printf("%s undefined_app: -> %s", bad ? "FAIL" : "PASS", out ? out : "(null)\n");
  if (bad && out) printf("  (expected to contain: vm_call: App is not defined)\n");
  free(out);
  vm_close(vm);
  return bad;
}

static long now_ms(void) {
  struct timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  return t.tv_sec * 1000L + t.tv_nsec / 1000000L;
}

static int expect_output(void *vm, const char *method, const char *label, const char *needle) {
  char *out = vm_call(vm, method, "");
  int bad = (out == NULL) || (strstr(out, needle) == NULL);
  printf("%s %s: %s -> %s\n", bad ? "FAIL" : "PASS", label, method, out ? out : "(null)");
  if (bad) printf("  (expected to contain: %s)\n", needle);
  free(out);
  return bad;
}

static int test_task_outlives_call(void) {
  const char *boot =
    "class Demo\n"
    "  def start(a); @t = Task.new { sleep_ms 300; :slept }; print \"started\"; end\n"
    "  def check(a); print \"status:#{@t.status} value:#{@t.value}\"; end\n"
    "end\n"
    "App = Demo.new\n";
  void *vm = vm_open(boot);
  if (!vm) { printf("FAIL outlives_call: vm_open returned NULL\n"); return 1; }
  long t0 = now_ms();
  char *out = vm_call(vm, "start", "");
  long took = now_ms() - t0;
  int bad = (out == NULL) || (strstr(out, "started") == NULL) || took >= 200;
  printf("%s outlives_call: start returned after %ld ms -> %s\n", bad ? "FAIL" : "PASS", took, out ? out : "(null)");
  if (bad) printf("  (expected to return before the 300 ms task finishes)\n");
  free(out);
  bad |= expect_output(vm, "check", "outlives_call", "status:WAITING");
  long until = now_ms() + 600;
  while (now_ms() < until && vm_pump(vm)) usleep(10000);
  bad |= expect_output(vm, "check", "pump_finishes", "status:DORMANT value:slept");
  vm_close(vm);
  return bad;
}

static int test_persistent_vm(void) {
  const char *boot =
    "class Demo\n"
    "  def dispatch(a); print \"got:\"; print a; end\n"
    "end\n"
    "App = Demo.new\n";
  void *vm = vm_open(boot);
  if (!vm) { printf("FAIL persistent: vm_open returned NULL\n"); return 1; }
  char *out = vm_call(vm, "dispatch", "hello");
  int bad = (out == NULL) || (strstr(out, "got:hello") == NULL);
  printf("%s persistent: dispatch -> %s\n", bad ? "FAIL" : "PASS", out ? out : "(null)");
  free(out);
  vm_close(vm);
  return bad;
}

int main(void) {
  int fails = 0;
  fails += check("puts",      "puts \"hello #{1+2}\"", "hello 3");
  fails += check("exception", "raise \"boom\"",        "boom");
  fails += check("syntax",    "1 +",                    "");  /* must not crash */
  fails += test_persistent_vm();
  fails += test_vm_call_blocking_pop();
  fails += test_vm_call_undefined_app();
  fails += test_task_outlives_call();
  if (fails) { printf("\n%d failure(s)\n", fails); return 1; }
  printf("\nall passed\n");
  return 0;
}
