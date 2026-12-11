# libmruby builds for every target: their environment, the digest of their
# inputs that decides a rebuild, staging into an app's Vendor, and prism's
# generated headers.
# Read by the Rakefile, in its order.

def mruby_env(cfg)
  { "MRUBY_BUILD_DIR" => BUILD_DIR, "MRUBY_CONFIG" => File.absolute_path(cfg) }
end

DEFAULT_HOST_CONFIG = File.join(ROOT, "build_config", "r2p2-picoruby-darwin.rb")
SMOKE_CONFIG        = File.join(ROOT, "build_config", "r2p2-picoruby-host.rb")

def host_build_root(cfg)
  return BUILD_DIR if File.absolute_path(cfg) == DEFAULT_HOST_CONFIG
  File.join(BUILD_DIR, File.basename(cfg, ".rb"))
end

def host_env(cfg)
  mruby_env(cfg).merge("MRUBY_BUILD_DIR" => host_build_root(cfg))
end

def host_mruby_build(env, cfg)
  host = File.join(host_build_root(cfg), "host")
  mruby_build(env, File.join(host, ".r2p2-inputs"), File.join(host, "lib", "libmruby.a"))
end

def build_config_path(config)
  File.absolute_path(config, File.join(ROOT, "build_config"))
end

def repo_files(*pathspecs)
  IO.popen(["git", "-C", ROOT, "ls-files", "--cached", "--others", "--exclude-standard", "-z", "--", *pathspecs], &:read).split("\0")
end

def picoruby_sha
  return "" unless File.directory?(File.join(PICORUBY_SRC, ".git"))
  `git -C #{PICORUBY_SRC.shellescape} rev-parse HEAD`.strip
end

def repo_gem_files
  rakes = repo_files(":(glob)mrbgems/**/mrbgem.rake", ":(glob)examples/**/mrbgem.rake").sort
  [rakes, repo_files(*rakes.map { |f| File.dirname(f) }).sort.select { |f| File.file?(File.join(ROOT, f)) }]
end

def file_digests(files)
  files.map { |f| "#{f} #{Digest::SHA256.file(File.join(ROOT, f)).hexdigest}" }
end

def build_stamp(config)
  cfg = build_config_path(config)
  rakes, files = repo_gem_files
  Digest::SHA256.hexdigest([picoruby_sha, Digest::SHA256.file(cfg).hexdigest, *file_digests(rakes), *files].join("\n"))
end

MRUBY_BUILD_ENV = /\A(PICORB_|MRB_|MRUBY_|R2P2_|TARGET_|IOS_MIN\z|WATCHOS_MIN\z|SPINEL\z|CONFIG\z|OS\z|TEST_TASK\z|(CC|CXX|LD|AR|YACC|CFLAGS|CXXFLAGS|LDFLAGS)\z)/

def mruby_inputs_digest(env)
  return nil unless env["MRUBY_CONFIG"].start_with?(File.join(ROOT, "build_config", ""))
  return nil unless `git -C #{PICORUBY_SRC.shellescape} status --porcelain --ignore-submodules=none`.empty?
  gem_files = Dir.glob("{mrbgems,examples}/**/mrbgem.rake", base: ROOT).flat_map do |rake|
    dir = File.dirname(rake)
    tracked = repo_files(dir)
    next tracked unless tracked.empty?
    Dir.glob("#{dir}/**/*", File::FNM_DOTMATCH, base: ROOT)
  end
  files = (repo_files("build_config", ".github/aot-pins.yml") + gem_files).uniq.sort.select { |f| File.file?(File.join(ROOT, f)) }
  vars = ENV.to_h.merge(env).select { |k, _| k.match?(MRUBY_BUILD_ENV) }.sort.map { |k, v| "#{k}=#{v}" }
  Digest::SHA256.hexdigest([picoruby_sha, `xcrun clang --version`, *vars, *file_digests(files),
                            *external_gem_digests(env["MRUBY_CONFIG"])].join("\n"))
end

# A build_config that pulls in picoruby-ppism compiles it from the sibling
# mruby_pl checkout (rakelib/ppism.rake's PPISM_DIR), outside this repo, so
# its files are inputs the repo-file digest above cannot see.
def external_gem_digests(cfg)
  return [] unless File.file?(cfg) && File.read(cfg).include?("picoruby-ppism")
  (ppism_source_files + r2p_gem_files).map { |f| "#{f} #{Digest::SHA256.file(f).hexdigest}" }
end

# picoruby-prism-ast and picoruby-ppism-r2p sit next to picoruby-ppism; the
# Ruby that r2p compiles is lib/ppism/ruby_to_perl*, already in ppism_source_files.
def r2p_gem_files
  %w[picoruby-prism-ast picoruby-ppism-r2p]
    .flat_map { |g| Dir.glob(File.join(File.dirname(PPISM_DIR), g, "**", "*")) }
    .select { |f| File.file?(f) }.sort
end

# The gem dir holds only the C parser and mrbgem.rake; the Ruby it compiles
# is the checkout's lib/ppism.rb and lib/ppism/ (spec.rbfiles), next to it.
def ppism_source_files
  lib = File.join(File.dirname(PPISM_DIR), "lib")
  [PPISM_DIR, File.join(lib, "ppism")]
    .flat_map { |d| Dir.glob(File.join(d, "**", "*")) }
    .push(File.join(lib, "ppism.rb")).select { |f| File.file?(f) }.sort
end

def mruby_build_record(inputs, output)
  stat = File.stat(output)
  "#{inputs} #{stat.size} #{stat.mtime.to_r}"
end

def mruby_build(env, record, output)
  want = mruby_inputs_digest(env)
  if want && File.file?(output) && File.file?(record) && File.read(record) == mruby_build_record(want, output)
    puts "#{output.sub("#{ROOT}/", "")}: picoruby, build_config and this repo's gems unchanged since it was built — not running the mruby build"
    return File.read(record)
  end
  rm_f record
  sh env, "cd #{PICORUBY_SRC.shellescape} && rake"
  yield if block_given?
  return nil unless want && File.file?(output) && mruby_inputs_digest(env) == want
  File.write(record, mruby_build_record(want, output))
  File.read(record)
end

# mruby's compile rule rebuilds an object only when its .c is newer, so a
# build/<name>/ left from an earlier picoruby or an earlier build_config
# survives both untouched. `rake refresh` is the trap: a freshly fetched tree's
# files can carry mtimes OLDER than the .o files already in build/, so every
# object looks up to date, nothing recompiles, and the lib task reports success
# while staging the previous picoruby's archive. The app then fails to link
# against a symbol that moved — the error names the symbol, never the stale
# directory. Stamp each build dir with its inputs and wipe it when they change.
def invalidate_stale_build(config, build_name)
  want  = build_stamp(config)
  dir   = File.join(BUILD_DIR, build_name)
  stamp = File.join(dir, ".r2p2-build-stamp")
  if File.directory?(dir) && (!File.file?(stamp) || File.read(stamp).strip != want)
    puts "build/#{build_name}: picoruby, build_config, or the mrbgem.rake or file set of a gem in this repo changed since it was built — rebuilding from scratch"
    rm_rf dir
  end
  want
end

# Cross-build libmruby.a with the given build_config and stage the archive +
# picoruby headers under <vendor_dir>. `build_name` is the MRuby build name (the
# build/<name>/ output dir). Shared by each example's lib task.
def stage_libmruby(config, build_name, vendor_dir, &after_build)
  stamp = invalidate_stale_build(config, build_name)
  cfg = build_config_path(config)
  dir = File.join(BUILD_DIR, build_name)
  lib = File.join(dir, "lib", "libmruby.a")
  built = mruby_build(mruby_env(cfg), File.join(dir, ".r2p2-inputs"), lib, &after_build)
  File.write(File.join(dir, ".r2p2-build-stamp"), stamp)
  raise "expected #{lib} not found" unless File.file?(lib)
  staged = File.join(vendor_dir, ".r2p2-staged")
  if built && File.file?(staged) && File.read(staged) == "#{build_name} #{built}"
    puts "#{vendor_dir.sub("#{ROOT}/", "")} already holds this #{build_name} libmruby.a — not staging"
    return
  end
  rm_rf vendor_dir
  mkdir_p File.join(vendor_dir, "lib")
  mkdir_p File.join(vendor_dir, "include")
  cp lib, File.join(vendor_dir, "lib", "libmruby.a")
  cp_r File.join(PICORUBY_SRC, "include", "."), File.join(vendor_dir, "include")
  File.write(staged, "#{build_name} #{built}") if built
  puts "Staged #{build_name} libmruby.a + headers under #{vendor_dir}"
end

# The vendored prism (mrbgems/mruby-compiler, and the copy under picoruby-mruby's
# mruby) ships its templates but not the files they generate; templates/template.rb
# produces include/prism/ast.h and the sources beside it. The host mrbc (picoruby's
# build_mrbc_exec hook) compiles prism during the presym scan, before any
# mrbgem.rake can run the generator, so on a clean clone the build aborts on the
# missing header. Generate them right after every fetch, so a refresh onto another
# prism replaces what the previous one generated. Skips a copy whose template.rb is
# absent (template layout differs); the generator is idempotent.
PRISM_TEMPLATE_DIRS = [
  File.join(PICORUBY_SRC, "mrbgems", "mruby-compiler", "lib", "prism"),
  File.join(
    PICORUBY_SRC,
    "mrbgems", "picoruby-mruby", "lib", "mruby",
    "mrbgems", "mruby-compiler", "lib", "prism"
  ),
]

def generate_prism_templates(stale_only: false)
  PRISM_TEMPLATE_DIRS.each do |dir|
    ast = File.join(dir, "include", "prism", "ast.h")
    inputs = Dir.glob(File.join(dir, "templates", "**", "*")) + [File.join(dir, "config.yml")]
    next if stale_only && File.exist?(ast) &&
            inputs.none? { |f| File.file?(f) && File.mtime(f) > File.mtime(ast) }
    template = File.join(dir, "templates", "template.rb")
    unless File.exist?(template)
      puts "prism templates: template.rb absent (#{template}); skipping"
      next
    end
    sh "cd #{dir.shellescape} && #{RbConfig.ruby.shellescape} templates/template.rb"
  end
end
