# Host twin of r2p2-picoruby-ios-repl-sim.rb's gem set plus picoruby-ppism,
# so `rake smoke:ppism` can run Perl through repl_eval (the same bridge the
# iOS REPL app links) without a Simulator. The bench gems are left out: they
# need Metal / AOT output that has nothing to do with ppism. `rake smoke:picorake`
# runs the REPL's Rakefile pane on it too, and `rake smoke:r2p` Ruby -> Perl.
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
  # Ppism::RubyToPerl builds its values with Struct, which no picoruby gembox
  # carries; named by path like mruby-catch.
  conf.gem gemdir: "#{MRUBY_ROOT}/mrbgems/picoruby-mruby/lib/mruby/mrbgems/mruby-struct"
  conf.gem gemdir: File.expand_path("../picoruby-prism-ast", PPISM_GEMDIR)
  conf.gem gemdir: File.expand_path("../picoruby-ppism-r2p", PPISM_GEMDIR)

  # picorake for the REPL's Rakefile pane: picorake-cli (with its core gem),
  # pinned to a picorake commit, and the example gem that runs it.
  conf.gem github: "bash0C7/picorake", path: "mrbgems/picorake-cli",
           checksum_hash: "df6dc4d56640aa90e6ca6295e5bde727b4d4c202"
  conf.gem File.expand_path("../examples/ios/repl/picoruby-picorake_repl", __dir__)
end
