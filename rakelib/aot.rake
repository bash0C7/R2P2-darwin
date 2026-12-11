# rakelib/aot.rake — keeps every spinel/spinel-mrbgem-compiled AOT kernel
# (examples/ios/*/aot-kernel/*.rb) working against the pinned
# spinel/spinel-mrbgem commits recorded in .github/aot-pins.yml, and lets that
# pin be advanced deliberately once a candidate pair is verified to still work.
#
# spinel and spinel-mrbgem are external tools (never vendored): only their
# pinned commits are fetched into build/aot, the same way `cc` is discovered on
# PATH rather than checked in. The generated picoruby-<kernel>/ gem in each
# example dir is a reproducible build product (gitignored), not committed —
# regenerate it from source rather than hand-editing it. The gem runs spinel
# again when libmruby is built, with that build's C compiler, so SPINEL names
# build/aot's spinel unless the environment names another.
require "yaml"
require "fileutils"
require "open3"
require "prism"
require_relative "aot_perl"

AOT_PINS_FILE = File.join(ROOT, ".github", "aot-pins.yml")
AOT_SCRATCH   = File.join(BUILD_DIR, "aot")
AOT_SPINEL_DIR  = File.join(AOT_SCRATCH, "spinel")
AOT_MRBGEM_DIR  = File.join(AOT_SCRATCH, "spinel-mrbgem")
ENV["SPINEL"] ||= File.join(AOT_SPINEL_DIR, "bin", "spinel")

def aot_pins
  YAML.load_file(AOT_PINS_FILE)
end

# Every AOT kernel in the tree: examples/ios/<example>/aot-kernel/<kernel>.rb,
# a module of `def self.` methods typed with inline `#:` comments, generating
# a sibling examples/ios/<example>/picoruby-<kernel>/ mrbgem.
def aot_kernels
  Dir.glob(File.join(ROOT, "examples", "ios", "*", "aot-kernel", "*.rb")).map do |rb|
    example = File.basename(File.dirname(File.dirname(rb)))
    kernel  = File.basename(rb, ".rb")
    { example: example, kernel: kernel, dir: File.dirname(rb) }
  end
end

# The `Module.method` entries a kernel file exports: every `def self.` of its
# top-level modules.
def aot_entries(rb)
  Prism.parse_file(rb).value.statements.body.grep(Prism::ModuleNode).flat_map do |mod|
    defs = mod.body ? mod.body.body.grep(Prism::DefNode).select { |d| d.receiver.is_a?(Prism::SelfNode) } : []
    defs.map { |d| "#{mod.name}.#{d.name}" }
  end
end

def aot_git_head(dir)
  return nil unless Dir.exist?(dir)
  out, status = Open3.capture2("git", "-C", dir, "rev-parse", "HEAD")
  status.success? ? out.strip : nil
end

# Fetches only +ref+ of +url+ into a fresh +dest+.
def aot_fetch(url, dest, ref)
  FileUtils.rm_rf(dest)
  sh "git", "init", "--quiet", dest
  sh "git", "-C", dest, "fetch", "--quiet", "--depth", "1", url, ref
  sh "git", "-C", dest, "checkout", "--quiet", "FETCH_HEAD"
end

def aot_build_spinel(dest, ref)
  return if aot_git_head(dest) == ref
  aot_fetch("https://github.com/matz/spinel.git", dest, ref)
  sh "make", "-C", dest, "deps"
  sh "make", "-C", dest
end

def aot_checkout_spinel_mrbgem(dest, ref)
  return if aot_git_head(dest) == ref
  aot_fetch("https://github.com/bash0C7/spinel-mrbgem.git", dest, ref)
end

def aot_regen_kernel(k)
  gem_dir = k[:gem_dir] || File.join(File.dirname(k[:dir]), "picoruby-#{k[:kernel]}")
  rb = File.join(k[:dir], "#{k[:kernel]}.rb")
  FileUtils.rm_rf(gem_dir)
  sh({ "SPINEL" => File.join(AOT_SPINEL_DIR, "bin", "spinel") }, RbConfig.ruby, File.join(AOT_MRBGEM_DIR, "spinel-mrbgem.rb"),
     rb, *aot_entries(rb), "-o", k[:kernel], "-d", File.dirname(gem_dir))
end

# A Perl program goes through ppism first: its Ruby lands in k[:dir], where
# spinel-mrbgem then reads it like an aot-kernel/*.rb.
def aot_regen_perl_kernel(k)
  FileUtils.mkdir_p(k[:dir])
  sh RbConfig.ruby, AotPerl.tool(PPISM_DIR), "kernel", k[:pl], k[:dir]
  aot_regen_kernel(k)
end

def aot_lib_tasks(example)
  %W[ios:#{example}:lib ios:#{example}:device:lib ios:#{example}:mac:lib].select { |t| Rake::Task.task_defined?(t) }
end

aot_kernels.each do |k|
  gem_rake = File.join(File.dirname(k[:dir]), "picoruby-#{k[:kernel]}", "mrbgem.rake")
  file gem_rake => [File.join(k[:dir], "#{k[:kernel]}.rb"), AOT_PINS_FILE] do
    Rake::Task["aot:setup"].invoke
    aot_regen_kernel(k)
  end
  aot_lib_tasks(k[:example]).each { |t| Rake::Task[t].enhance([gem_rake]) }
end

AotPerl.kernels(ROOT, BUILD_DIR).each do |k|
  gem_rake = File.join(k[:gem_dir], "mrbgem.rake")
  sources  = [k[:pl], AOT_PINS_FILE, AotPerl.tool(PPISM_DIR)] + ppism_source_files
  file gem_rake => sources do
    Rake::Task["aot:setup"].invoke
    aot_regen_perl_kernel(k)
  end
  aot_lib_tasks(k[:example]).each { |t| Rake::Task[t].enhance([gem_rake]) }
end

namespace :aot do
  desc "Print the pinned spinel/spinel-mrbgem commits (.github/aot-pins.yml)"
  task :pins do
    p = aot_pins
    puts "spinel:        #{p['spinel']}"
    puts "spinel-mrbgem: #{p['spinel-mrbgem']}"
  end

  desc "Fetch the pinned spinel (and build it) and spinel-mrbgem under build/aot (env SPINEL_REF/SPINEL_MRBGEM_REF override the pin file; skips work already at that commit)"
  task :setup do
    p = aot_pins
    aot_build_spinel(AOT_SPINEL_DIR, ENV["SPINEL_REF"] || p["spinel"])
    aot_checkout_spinel_mrbgem(AOT_MRBGEM_DIR, ENV["SPINEL_MRBGEM_REF"] || p["spinel-mrbgem"])
  end

  desc "Regenerate every AOT kernel gem from build/aot's spinel+spinel-mrbgem"
  task regen: :setup do
    aot_kernels.each { |k| aot_regen_kernel(k) }
    AotPerl.kernels(ROOT, BUILD_DIR).each { |k| aot_regen_perl_kernel(k) }
  end

  desc "Regenerate every kernel, then Simulator-build every example that has one — the deterministic 'does the pin still work' check"
  task refresh: :regen do
    (aot_kernels + AotPerl.kernels(ROOT, BUILD_DIR)).map { |k| k[:example] }.uniq.each do |example|
      %w[lib gen build].each { |step| Rake::Task["ios:#{example}:#{step}"].invoke }
    end
  end

  desc "Try candidate spinel/spinel-mrbgem refs; adopt into .github/aot-pins.yml only if aot:refresh passes"
  task :bump_pins, [:spinel_ref, :spinel_mrbgem_ref] do |_t, args|
    raise "usage: rake aot:bump_pins[<spinel_ref>,<spinel_mrbgem_ref>]" unless args[:spinel_ref] && args[:spinel_mrbgem_ref]

    ENV["SPINEL_REF"]        = args[:spinel_ref]
    ENV["SPINEL_MRBGEM_REF"] = args[:spinel_mrbgem_ref]
    %w[setup regen refresh].each { |t| Rake::Task["aot:#{t}"].reenable }
    aot_kernels.map { |k| k[:example] }.uniq.each do |example|
      %w[lib gen build].each { |step| Rake::Task["ios:#{example}:#{step}"].reenable }
    end
    Rake::Task["aot:refresh"].invoke

    File.write(AOT_PINS_FILE, <<~YAML)
      # Single source of truth for the spinel/spinel-mrbgem commits this repo's AOT
      # kernels (examples/ios/*/aot-kernel/) are verified against. Read by
      # `rake aot:*` (Rakefile / rakelib/aot.rake) and by .github/workflows/ci.yml —
      # never hardcode either ref anywhere else.
      spinel: #{args[:spinel_ref]}
      spinel-mrbgem: #{args[:spinel_mrbgem_ref]}
    YAML
    puts "adopted spinel=#{args[:spinel_ref]} spinel-mrbgem=#{args[:spinel_mrbgem_ref]} -- review and commit .github/aot-pins.yml"
  end
end
