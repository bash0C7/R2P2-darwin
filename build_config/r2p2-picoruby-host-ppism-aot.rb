# Host twin of r2p2-picoruby-host-ppism.rb plus the Perl AOT gem
# (picoruby-fib_pl), so `rake smoke:ppism_aot` can run the REPL's Perl AOT
# comparison through repl_eval without a Simulator. Its own config, so that
# smoke:ppism does not need spinel or spinel-mrbgem.
PPISM_GEMDIR = ENV["PPISM_DIR"] ||
  File.expand_path("../../mruby_pl/picoruby-ppism", __dir__)

MRuby::Build.new("host") do |conf|
  conf.toolchain :clang

  conf.cc.defines << "MRB_TICK_UNIT=4"
  conf.cc.defines << "MRB_TIMESLICE_TICK_COUNT=3"
  conf.cc.defines << "PICORB_ALLOC_ALIGN=8"
  conf.cc.defines << "PICORB_ALLOC_ESTALLOC"
  conf.cc.defines << "PICORB_PLATFORM_POSIX"
  conf.cc.defines << "PICORB_PLATFORM_DARWIN"
  conf.cc.defines << "MRB_INT64"
  conf.cc.defines << "MRB_NO_BOXING"
  conf.cc.defines << "MRB_UTF8_STRING"

  conf.ports :darwin, :posix
  conf.picoruby
  conf.gem core: "mruby-compiler"

  conf.gembox "mruby-posix"
  conf.gembox "core"
  conf.gembox "stdlib"
  conf.gembox "shell"
  conf.gem gemdir: File.expand_path("../mrbgems/hal-machine-darwin", __dir__)
  conf.gem gemdir: File.expand_path("../mrbgems/hal-console-darwin", __dir__)

  # ppism's Racc runtime ends a parse with catch/throw; named by path so the
  # dependency resolves to the vendored mruby's gem, not the mgem list.
  conf.gem gemdir: "#{MRUBY_ROOT}/mrbgems/picoruby-mruby/lib/mruby/mrbgems/mruby-catch"
  conf.gem gemdir: PPISM_GEMDIR
  # spinel-mrbgem-generated from examples/ios/repl/aot-kernel/fib.pl (rake aot:regen):
  # native FibPl.run / FibPl.source.
  conf.gem gemdir: File.expand_path("../examples/ios/repl/picoruby-fib_pl", __dir__)
end
