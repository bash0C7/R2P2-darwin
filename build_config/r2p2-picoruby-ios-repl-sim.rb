# iOS Simulator (arm64) full-REPL cross-build for picoruby → libmruby.a for the
# iphonesimulator SDK. prism compiler + VM are baked in, so Ruby is compiled &
# run at runtime in-app. Follows the cross-build shape of picoruby's
# r2p2-picoruby-pico2.rb (target cc + host_command) with the Darwin defines of
# build_config/r2p2-picoruby-darwin.rb.
#
# iOS IS POSIX (shared Darwin/XNU with macOS), so PICORB_PLATFORM_POSIX is
# defined and the complete mruby-posix/core/stdlib/shell gemboxes from
# picoruby's build_config/default.rb are pulled in.
#
# Excluded vs default.rb: "minimum" (its posix? branch pulls host-only binaries
# mruby-bin-mrbc / picoruby-bin-picoruby that a cross-build can't produce) and
# "networking" / OpenSSL (socket stack is out of scope). mruby-compiler + the
# picoruby VM are added directly.

sdk_path = `xcrun --sdk iphonesimulator --show-sdk-path`.strip
clang    = `xcrun --sdk iphonesimulator --find clang`.strip
ar       = `xcrun --sdk iphonesimulator --find ar`.strip
ios_min  = ENV["IOS_MIN"] || "17.0"

MRuby::CrossBuild.new("ios-repl-sim") do |conf|
  conf.toolchain :clang

  # The gcc/clang toolchain adds -lm by default, but libm is part of libSystem
  # on Apple platforms and the SDK marks it unavailable as a separate library.
  # Remove it to avoid link failure.
  conf.linker.libraries.delete("m")

  conf.cc.command       = clang
  conf.linker.command   = clang
  conf.archiver.command = ar
  conf.cc.host_command  = "clang"   # builds mrbc / compiler for the host

  conf.cc.flags << "-arch" << "arm64"
  conf.cc.flags << "-isysroot" << sdk_path
  conf.cc.flags << "-mios-simulator-version-min=#{ios_min}"

  conf.cc.defines << "MRB_TICK_UNIT=4"
  conf.cc.defines << "MRB_TIMESLICE_TICK_COUNT=3"
  conf.cc.defines << "PICORB_ALLOC_ALIGN=8"
  conf.cc.defines << "PICORB_ALLOC_ESTALLOC"
  conf.cc.defines << "PICORB_PLATFORM_POSIX"   # iOS IS POSIX
  conf.cc.defines << "PICORB_PLATFORM_DARWIN"  # ...and darwin (additive)
  conf.cc.defines << "MRB_INT64"
  conf.cc.defines << "MRB_NO_BOXING"
  conf.cc.defines << "MRB_UTF8_STRING"

  # iOS port selection: darwin first, posix fallback.
  conf.ports :darwin, :posix

  conf.picoruby

  # minimum.gembox replacement without its host-only binaries (mruby-bin-mrbc /
  # picoruby-bin-picoruby): a cross-build can't produce host-runnable binaries.
  # The host mrbc tool is built by picoruby's build_mrbc_exec hook.
  conf.gem core: "mruby-compiler"

  # spinel-mrbgem-generated AOT mrbgem: registers the native `BenchTick.tick`
  # (no require needed under PICORB_VM_MRUBY). The interpreted baseline is
  # defined in Ruby in the repl seed so the two can be benchmarked side by side.
  conf.gem File.expand_path("../examples/ios/repl/picoruby-bench_tick", __dir__)
  # Perl AOT: spinel-mrbgem-generated from aot-kernel/fib.pl through ppism (rake
  # aot:regen); registers the native `FibPl.run` / `FibPl.source`.
  conf.gem File.expand_path("../examples/ios/repl/picoruby-fib_pl", __dir__)

  # Hand-written native mrbgem: runs the same bench_tick recurrence on the
  # GPU (Metal), via the PicoGPUBenchDarwin Swift package linked at app link
  # time (project.yml). Kernel.gpu_bench_tick, require-free like bench_tick.
  conf.gem File.expand_path("../examples/ios/repl/picoruby-gpu_bench", __dir__)

  conf.gembox "mruby-posix"
  conf.gembox "core"
  conf.gembox "stdlib"
  conf.gembox "shell"
  conf.gem gemdir: File.expand_path("../mrbgems/hal-machine-darwin", __dir__)
  conf.gem gemdir: File.expand_path("../mrbgems/hal-console-darwin", __dir__)

  # Perl in the REPL: picoruby-ppism from the sibling mruby_pl checkout
  # (PPISM_DIR overrides). Its Racc runtime needs mruby-catch, named by path
  # so it resolves to the vendored mruby's gem.
  conf.gem gemdir: "#{MRUBY_ROOT}/mrbgems/picoruby-mruby/lib/mruby/mrbgems/mruby-catch"
  ppism = ENV["PPISM_DIR"] || File.expand_path("../../mruby_pl/picoruby-ppism", __dir__)
  conf.gem gemdir: ppism
  # Ruby -> Perl in the REPL: Prism.parse over the compiler's own prism
  # (picoruby-prism-ast) and Ppism::RubyToPerl, both next to picoruby-ppism.
  # RubyToPerl builds its values with Struct, which no picoruby gembox
  # carries; named by path like mruby-catch.
  conf.gem gemdir: "#{MRUBY_ROOT}/mrbgems/picoruby-mruby/lib/mruby/mrbgems/mruby-struct"
  conf.gem gemdir: File.expand_path("../picoruby-prism-ast", ppism)
  conf.gem gemdir: File.expand_path("../picoruby-ppism-r2p", ppism)

  # The REPL's Rakefile pane: picorake-cli (with its core gem), pinned to a
  # picorake commit, and the example gem that runs it. Not picorake-spawn or
  # picorake-bin: an iOS app cannot start processes, and picorake-bin builds a
  # host executable a cross-build cannot produce.
  conf.gem github: "bash0C7/picorake", path: "mrbgems/picorake-cli",
           checksum_hash: "df6dc4d56640aa90e6ca6295e5bde727b4d4c202"
  conf.gem File.expand_path("../examples/ios/repl/picoruby-picorake_repl", __dir__)
end
