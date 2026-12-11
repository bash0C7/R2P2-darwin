# The REPL's way into picorake: writes the Rakefile typed in the app to a work
# dir and runs Picorake::CLI there. The build_config names picorake-cli
# (pinned to a picorake commit); this gem only depends on it by name.
MRuby::Gem::Specification.new("picoruby-picorake_repl") do |spec|
  spec.license = "MIT"
  spec.author  = "bash0C7"
  spec.summary = "Run a Rakefile typed in the iOS REPL with picorake"

  spec.add_dependency "picorake-cli"
  spec.add_dependency "mruby-io", gemdir: "#{MRUBY_ROOT}/mrbgems/picoruby-mruby/lib/mruby/mrbgems/mruby-io"
  spec.add_dependency "mruby-dir", gemdir: "#{MRUBY_ROOT}/mrbgems/picoruby-mruby/lib/mruby/mrbgems/mruby-dir"
  # Picorake::CLI's file_stamper reads mtimes through File::Stat.
  spec.add_dependency "mruby-file-stat", gemdir: "#{MRUBY_ROOT}/mrbgems/mruby-file-stat"
  spec.add_dependency "picoruby-require"
end
