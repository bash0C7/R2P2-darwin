require "shellwords"
require "rbconfig"
require "digest"
require_relative "rakelib/devicectl"
require_relative "rakelib/regress"

ROOT          = __dir__
PICORUBY_REPO = ENV["PICORUBY_REPO"] || "https://github.com/picoruby/picoruby.git"
PICORUBY_REF  = ENV["PICORUBY_REF"]  || "master"
PICORUBY_SRC  = File.join(ROOT, "vendor", "picoruby")
BUILD_DIR     = File.join(ROOT, "build")
# picoruby-ppism (Perl in the REPL) and its tools/aot.rb (Perl AOT kernels),
# from the sibling mruby_pl checkout. Here, not in rakelib/ppism.rake, because
# rakelib/aot.rake loads first and needs it too.
PPISM_DIR     = ENV["PPISM_DIR"] || File.expand_path("../mruby_pl/picoruby-ppism", ROOT)

# The rest of the tasks, by topic. Loaded here, in this order, and not as
# rakelib/*.rake: those load after the Rakefile, but a later part uses what an
# earlier one defines while the file is read (the sweep reads IOS_EXAMPLES).
require_relative "rakelib/build_support"
require_relative "rakelib/xcode_support"
require_relative "rakelib/ios_tasks"
require_relative "rakelib/determinism_tasks"
require_relative "rakelib/regress_tasks"
require_relative "rakelib/smoke_tasks"

desc "Remove build output and every example's staged Vendor (keeps vendor/picoruby)"
task :clean do
  rm_rf BUILD_DIR
  Dir.glob(File.join(ROOT, "examples", "*", "*", "Vendor")).each { |dir| rm_rf dir }
end

desc "Remove build output and vendor/picoruby"
task clobber: :clean do
  rm_rf PICORUBY_SRC
end
