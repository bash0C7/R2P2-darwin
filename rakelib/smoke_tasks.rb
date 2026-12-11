# The bridge smoke test on a host build of picoruby.
# Read by the Rakefile, in its order.

# Links bridge/picoruby_bridge.c plus `main_c` against a host build's
# libmruby.a into the executable `out`.
def link_bridge(config, main_c, out)
  lib = File.join(host_build_root(config), "host", "lib", "libmruby.a")

  # Defines must match what the host build compiled libmruby.a with, so the
  # bridge sees the same ABI (no-boxing, int64, estalloc, task scheduler).
  # MRB_BASELINE_PROFILE=1 is not in the config: picoruby-mruby adds it
  # build-wide whenever PICORB_PLATFORM_POSIX is set, and it changes
  # sizeof(mrb_state). Audit against the `-D` flags of a `rake -v` build log
  # when either side changes.
  defines = %w[
    PICORB_ALLOC_ESTALLOC PICORB_ALLOC_ALIGN=8
    MRB_NO_BOXING MRB_INT64 MRB_UTF8_STRING
    PICORB_PLATFORM_POSIX PICORB_PLATFORM_DARWIN
    MRB_BASELINE_PROFILE=1
    MRB_TICK_UNIT=4 MRB_TIMESLICE_TICK_COUNT=3
    MRB_USE_TASK_SCHEDULER=1 MRB_USE_VM_SWITCH_DISPATCH=1
  ].map { |d| "-D#{d}" }.join(" ")

  # picoruby.h uses angle-bracket includes for mrc_common.h (mruby-compiler),
  # mruby.h (picoruby-mruby/lib/mruby), and prism.h (mruby-compiler/lib/prism).
  # The host build's include/ supplies the generated presym/id.h.
  # task.h is in mruby-task/include.
  includes = [
    File.join(PICORUBY_SRC, "include"),
    File.join(PICORUBY_SRC, "mrbgems", "mruby-compiler", "include"),
    File.join(PICORUBY_SRC, "mrbgems", "mruby-compiler", "lib", "prism", "include"),
    # Newer picoruby keeps prism under vendor/ and generates ast.h into the
    # build tree.
    File.join(PICORUBY_SRC, "mrbgems", "mruby-compiler", "vendor", "prism", "include"),
    File.join(host_build_root(config), "prism", "include"),
    File.join(PICORUBY_SRC, "mrbgems", "picoruby-mruby", "lib", "mruby", "include"),
    File.join(PICORUBY_SRC, "mrbgems", "picoruby-mruby", "include"),
    File.join(host_build_root(config), "host", "include"),
    File.join(PICORUBY_SRC, "mrbgems", "picoruby-mruby", "lib", "mruby",
              "mrbgems", "mruby-task", "include"),
    File.join(ROOT, "bridge"),
  ].map { |p| "-I #{p.shellescape}" }.join(" ")

  sh "clang #{defines} #{includes} " \
     "#{File.join(ROOT, "bridge", main_c).shellescape} " \
     "#{File.join(ROOT, "bridge", "picoruby_bridge.c").shellescape} " \
     "#{lib.shellescape} -o #{out.shellescape}"
end

desc "Compile + run the bridge smoke test on the host"
task smoke: "host:lib" do
  out = "/tmp/picoruby_smoke"
  link_bridge(SMOKE_CONFIG, "smoke_test.c", out)
  sh out
end
