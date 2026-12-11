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

# Names of the physical devices devicectl reports as "connected" right now. A
# paired but absent device is "available (paired)", and a stale one
# "unavailable"; Simulators are listed too and are never a target here.
def devicectl_connected_names
  Devicectl.connected_names(`xcrun devicectl list devices`)
end

# DEVICE_NAME pins which paired device the device: tasks target, matched as a
# substring of the name devicectl and xcodebuild print. Needed whenever more
# than one device of a platform is paired and none of them reports "connected":
# the fallbacks below then choose by list order, which is arbitrary and readily
# lands on a device that is locked, absent, or simply the wrong one.
def device_name_filter(rows)
  Devicectl.filter_by_name(rows, ENV["DEVICE_NAME"])
end

# nil when xcodebuild lists no device destination of the platform (a Watch
# drops off within seconds of its screen going dark); the signed build does not
# need the device, so device_build then builds for generic/platform.
def connected_destination(proj, scheme, platform)
  lines = `xcodebuild -project #{proj.shellescape} -scheme #{scheme} -showdestinations 2>/dev/null`.lines
          .grep(/platform:#{platform},/).reject { |l| l =~ /Simulator|placeholder/ }
  return nil if lines.empty?
  lines = device_name_filter(lines)
  connected = devicectl_connected_names
  line = lines.find { |l| connected.any? { |n| l.include?("name:#{n}") } } ||
         lines.find { |l| l !~ /error:/ }
  line&.match(/id:(\S+?),?\s/)&.captures&.first
end

# Signed device build against the connected device. Automatic signing resolves
# the team set in the example's project.yml. -allowProvisioningUpdates alone
# only refreshes profiles/certificates; registering a device the team has not
# seen (or whose Personal Team registration has expired) additionally needs
# -allowProvisioningDeviceRegistration (see `xcodebuild -help`).
def device_build(proj, scheme, derived, archs:, platform: "iOS")
  dest = connected_destination(proj, scheme, platform)
  destination, registration = dest ? ["id=#{dest}", " -allowProvisioningDeviceRegistration"] :
                                     ["generic/platform=#{platform}", ""]
  sh "xcodebuild -project #{proj.shellescape} -scheme #{scheme} " \
     "-destination '#{destination}' " \
     "-derivedDataPath #{derived.shellescape} " \
     "ARCHS=#{archs} -allowProvisioningUpdates#{registration} build"
end

# The iPad app built for Mac Catalyst: a macOS app, so "Sign to Run Locally"
# (ad-hoc, no Apple ID in Xcode) launches it. Run as "Designed for iPad"
# instead, the iOS build would need a team's signature: ad-hoc is refused for
# the iOS SDK, and macOS refuses to launch it unprovisioned (LS error -10673).
def catalyst_build(proj, scheme, derived)
  sh "xcodebuild -project #{proj.shellescape} -scheme #{scheme} " \
     "-destination 'platform=macOS,arch=arm64,variant=Mac Catalyst' " \
     "-derivedDataPath #{derived.shellescape} " \
     "CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= build"
end

# Unsigned generic-device build: compiles and links the device app against
# the device libmruby.a with no connected device and no signing identity, so
# device-SDK-only breakage (an API the device SDK marks unavailable, a port
# symbol missing from the device archive) surfaces before the signing/install
# session. Signing and install stay with `device:build` / `device:run`.
def device_check_build(proj, scheme, derived, archs:, platform: "iOS")
  sh "xcodebuild -project #{proj.shellescape} -scheme #{scheme} " \
     "-destination 'generic/platform=#{platform}' " \
     "-derivedDataPath #{derived.shellescape} " \
     "ARCHS=#{archs} CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build"
end

# Simulator build. libmruby.a (and, where present, the PicoBLEDarwin Swift
# package) are arm64 only; restrict to arm64 so the linker does not reject them
# for the x86_64 slice of the generic simulator destination.
def sim_build(proj, scheme, derived, platform: "iOS Simulator", exclude_x86_64: true)
  archs = "ARCHS=arm64 ONLY_ACTIVE_ARCH=NO"
  archs += " EXCLUDED_ARCHS=x86_64" if exclude_x86_64
  sh "xcodebuild -project #{proj.shellescape} " \
     "-scheme #{scheme} -destination 'generic/platform=#{platform}' " \
     "-derivedDataPath #{derived.shellescape} " \
     "#{archs} build"
end

# Path to the built .app under <derived>/Build/Products; raises with the build
# task to run when absent. `products_glob` selects the platform products dir
# (e.g. "*-iphonesimulator", "*-iphoneos", "*-watchos").
def built_app(derived, products_glob, app_name, build_task)
  app = Dir.glob(File.join(derived, "Build", "Products", products_glob, "#{app_name}.app")).first
  raise "app not built; run `rake #{build_task}`" unless app
  app
end

# UDID of an available simulator for `device_label` ("iPhone" or "Apple
# Watch"). iPhone prefers the model named by SIM_NAME (default "iPhone 16e",
# the phone the examples are exercised on, so the Simulator matches the real
# screen) and falls back to the first available iPhone with a warning.
SIM_NAME = ENV["SIM_NAME"] || "iPhone 16e"

def first_available_sim(device_label)
  lines = `xcrun simctl list devices available`.lines.grep(/#{device_label}/)
  pick  = ->(l) { l&.match(/\(([0-9A-F-]{36})\)/)&.captures&.first }
  if device_label == "iPhone"
    udid = pick.(lines.find { |l| l.strip.start_with?("#{SIM_NAME} (") })
    return udid if udid
    warn "no #{SIM_NAME.inspect} simulator; using the first available iPhone (set SIM_NAME to pin one)"
  end
  udid = pick.(lines.first)
  raise "no available #{device_label} simulator" unless udid
  udid
end

# Boot the first available simulator matching `device_label` ("iPhone" or
# "Apple Watch"), then install and launch the app.
def sim_install_launch(device_label, app, bundle_id)
  udid = first_available_sim(device_label)
  sh "xcrun simctl boot #{udid} 2>/dev/null; true"
  sh "open -a Simulator"
  sh "xcrun simctl install #{udid} #{app.shellescape}"
  sh "xcrun simctl launch #{udid} #{bundle_id}"
end

# UDID of the reachable physical device matching `pattern` (/iPhone|iPad/ or
# /Watch/), preferring one that reports "connected"; `label` names it in the
# error message. Simulator rows and "unavailable" rows (another of the user's
# devices that is paired but not present) never shadow the device in reach.
def devicectl_udid(pattern, label)
  dev = Devicectl.pick_udid(`xcrun devicectl list devices`, pattern, name: ENV["DEVICE_NAME"])
  raise "no connected #{label} (xcrun devicectl list devices)" unless dev
  dev
end

# Install and launch the app on the connected device via devicectl.
def device_install_launch(pattern, label, app, bundle_id, launch_args: [], terminate_existing: false)
  dev = devicectl_udid(pattern, label)
  sh "xcrun devicectl device install app --device #{dev} #{app.shellescape}"
  flags = terminate_existing ? "--console --terminate-existing" : "--console"
  target = launch_args.empty? ? bundle_id.shellescape : "-- #{[bundle_id, *launch_args].shelljoin}"
  sh "xcrun devicectl device process launch #{flags} --device #{dev} #{target}"
end

# Simulator kept booted and never recreated/erased, so its DiagnosticReports
# history and epoch stay stable across observe runs (env SIM_UDID overrides).
FROZEN_SIM_UDID = "A38F6094-C80A-4670-9798-C101B2F38821"   # the iPhone 16e simulator

# Launch `app` on the frozen Simulator OBSERVE_N times (env, default 5) and
# classify each run OK or CRASH. `xcrun simctl launch --console-pty` is the
# only invocation found that captures both NSLog and print() output from a
# Simulator app process; it keeps streaming after the app itself is idle, so
# each run is bounded with a sleep (5s, or until the golden shows, at most 30s) + `simctl terminate` + TERM rather
# than waited on to exit. OK requires the example's `golden:` substring in the
# captured output AND no new crash report; CRASH is a new .ips file under the
# HOST's ~/Library/Logs/DiagnosticReports (Simulator app crashes land there,
# not under the per-device CoreSimulator data path — that path doesn't even
# exist on hosts that have never had a crash reported through it) whose
# filename starts with the app's process name (the bundle id's last
# component, e.g. "PicoRubyRunner") and whose mtime is at/after this run's
# launch time (so a report from a previous run isn't double-counted), or, as
# a fallback, the estalloc crash signature showing up in the captured output
# itself even if the .ips hasn't landed yet.
# Aborts if the N runs disagree — that means an uncontrolled input is still in
# play. Raw logs land in build/observe/<name>_run<i>.txt; the first OK run's
# output is saved as build/observe/<name>_golden.txt for future runs to diff.
def observe_iphone_sim
  udid = ENV["SIM_UDID"] || FROZEN_SIM_UDID
  return udid if `xcrun simctl list devices available`.include?(udid)
  udid = first_available_sim("iPhone")
  warn "observe: frozen simulator not on this host; using #{udid} (set SIM_UDID to pin one)"
  udid
end

def observe(name, app, bundle_id, golden:, launch_args: [], device_label: "iPhone")
  udid = device_label == "iPhone" ? observe_iphone_sim : first_available_sim(device_label)
  sh "xcrun simctl bootstatus #{udid} -b"
  n    = Integer(ENV["OBSERVE_N"] || 5)
  observe_dir = File.join(BUILD_DIR, "observe")
  mkdir_p observe_dir
  golden_path = File.join(observe_dir, "#{name}_golden.txt")
  crash_dir = File.expand_path("~/Library/Logs/DiagnosticReports")
  process_name = bundle_id.split(".").last

  sh "xcrun simctl install #{udid} #{app.shellescape}"

  statuses = (1..n).map do |i|
    sh "xcrun simctl terminate #{udid} #{bundle_id} 2>/dev/null; true"
    log = File.join(observe_dir, "#{name}_run#{i}.txt")
    launched_at = Time.now
    logf = File.open(log, "w")
    pid = Process.spawn("xcrun", "simctl", "launch", "--console-pty", udid, bundle_id, *launch_args,
                         out: logf, err: logf)
    sleep 5
    sleep 0.5 until File.read(log).include?(golden) || Time.now - launched_at > 30
    sh "xcrun simctl terminate #{udid} #{bundle_id} 2>/dev/null; true"
    sleep 1
    begin
      Process.kill("TERM", pid)
    rescue Errno::ESRCH
      # process already exited on its own between terminate and here
    end
    Process.wait(pid)
    logf.close
    output = File.read(log)

    new_crashes = Dir.exist?(crash_dir) ? Dir.glob(File.join(crash_dir, "*.ips")).select { |f|
      File.basename(f).start_with?("#{process_name}-") && File.mtime(f) >= launched_at
    } : []
    crashed = !new_crashes.empty? || output =~ /EXC_BAD_ACCESS|est_free|remove_free_block/
    # A Ruby exception at boot leaves the VM open (the bridge prints the
    # backtrace and carries on), so the golden line can still appear; the
    # backtrace header is the tell.
    ruby_error = output.include?("trace (most recent call last)") || output.include?("vm_open returned NULL")
    ok = !crashed && !ruby_error && output.include?(golden)
    status = crashed ? :crash : (ruby_error ? :ruby_error : (ok ? :ok : :unknown))
    detail = crashed && !new_crashes.empty? ? " (new: #{new_crashes.map { |f| File.basename(f) }.join(", ")})" : ""
    puts "run #{i}: #{status}#{detail}"

    if status == :ok
      if File.exist?(golden_path)
        puts "  GOLDEN #{File.read(golden_path) == output ? "match" : "mismatch"}"
      else
        cp log, golden_path
        puts "  golden saved: #{golden_path}"
      end
    end

    status
  end

  tally = statuses.tally
  puts "observe #{name}: #{tally} over #{n} runs"
  abort "NON-DETERMINISTIC observe: #{tally.inspect} — raw logs under #{observe_dir}" if tally.size > 1
  abort "observe #{name} failed: #{tally.inspect} — raw logs under #{observe_dir}" unless tally.keys == [:ok]
end

desc "Verify iOS/watchOS cross-build prerequisites (host builds: rake macos:check)"
task :check do
  failures = []
  if File.directory?("/Applications/Xcode.app") &&
     system("xcrun", "--sdk", "iphonesimulator", "--show-sdk-path", out: File::NULL, err: File::NULL)
    puts "iOS SDK:    ok"
  else
    warn "iOS SDK:    missing — install full Xcode.app (App Store); CLT alone is not enough"
    failures << "iOS SDK"
  end
  if system("which", "xcodegen", out: File::NULL, err: File::NULL)
    puts "xcodegen:   ok"
  else
    warn "xcodegen:   missing — run `brew install xcodegen`"
    failures << "xcodegen"
  end
  abort "check failed: #{failures.join(", ")}" unless failures.empty?
  puts "ok — next: rake ios (repl example on the Simulator, no signing needed)"
end

desc "Fetch picoruby into vendor/picoruby (env: PICORUBY_REPO / PICORUBY_REF; ~1.2GB with submodules)"
task :setup do
  unless Dir.exist?(PICORUBY_SRC)
    sh "git clone --recursive --branch #{PICORUBY_REF.shellescape} " \
       "#{PICORUBY_REPO.shellescape} #{PICORUBY_SRC.shellescape}"
  end
  generate_prism_templates(stale_only: true)
end

desc "Re-fetch PICORUBY_REF into the existing vendor/picoruby (env: PICORUBY_REPO / PICORUBY_REF)"
task :refresh do
  raise "vendor/picoruby absent; run `rake setup`" unless Dir.exist?(PICORUBY_SRC)
  sh "git -C #{PICORUBY_SRC.shellescape} fetch #{PICORUBY_REPO.shellescape} #{PICORUBY_REF.shellescape}"
  sh "git -C #{PICORUBY_SRC.shellescape} checkout -B #{PICORUBY_REF.shellescape} FETCH_HEAD"
  sh "git -C #{PICORUBY_SRC.shellescape} submodule update --init --recursive"
  sh "git -C #{PICORUBY_SRC.shellescape} submodule foreach --quiet --recursive git clean -ffdxq"
  sh "git -C #{PICORUBY_SRC.shellescape} clean -ffdxq"
  generate_prism_templates
end

# Defines the full ios:<name> namespace for one example app:
# lib/gen/build/run/all for the Simulator plus a device:{lib,build,run,all}
# sub-namespace. Paths derive from the parameters:
#   examples/ios/<dir>/<scheme>.xcodeproj, bundle com.bash0c7.picoruby.<scheme>,
#   build_config/r2p2-picoruby-ios-<name>-{sim,device}.rb,
#   build/ios-<name>-{sim,device} (libmruby), build/ios-<name>-app{,-device}
#   (derived data). `label` names the app in task descriptions; `lib_phrase`
#   states what the libmruby build includes (`device_lib_phrase` overrides it
#   for the device lib task).
def define_ios_example(name:, label:, dir:, scheme:, lib_phrase:, golden:, device_lib_phrase: lib_phrase, launch_args: [])
  app_dir        = File.join(ROOT, "examples", "ios", dir)
  proj           = File.join(app_dir, "#{scheme}.xcodeproj")
  bundle         = "com.bash0c7.picoruby.#{scheme}"
  vendor         = File.join(app_dir, "Vendor")
  derived        = File.join(ROOT, "build", "ios-#{name}-app")
  device_derived = File.join(ROOT, "build", "ios-#{name}-app-device")
  vendor_rel     = "examples/ios/#{dir}/Vendor"

  namespace :ios do
    namespace name do
      desc "Cross-build libmruby.a (Simulator) #{lib_phrase} and stage under #{vendor_rel} (env: IOS_MIN)"
      task lib: :setup do
        stage_libmruby("r2p2-picoruby-ios-#{name}-sim.rb", "ios-#{name}-sim", vendor)
      end

      desc "Generate the #{label} Xcode project from project.yml"
      task :gen do
        sh "cd #{app_dir.shellescape} && xcodegen generate"
      end

      desc "Build the #{label} app for the iOS Simulator"
      task :build do
        sim_build(proj, scheme, derived)
      end

      desc "Boot a simulator, install, and launch the #{label} app"
      task :run do
        app = built_app(derived, "*-iphonesimulator", scheme, "ios:#{name}:build")
        sim_install_launch("iPhone", app, bundle)
      end

      desc "Full #{label} Simulator pipeline: lib -> gen -> build -> run"
      task all: [:lib, :gen, :build, :run]

      desc "Observe #{label} launch N times on a frozen Simulator, classifying OK/CRASH (env: SIM_UDID, OBSERVE_N default 5)"
      task :observe do
        app = built_app(derived, "*-iphonesimulator", scheme, "ios:#{name}:build")
        observe(name, app, bundle, golden: golden, launch_args: launch_args)
      end

      namespace :device do
        desc "Cross-build libmruby.a (iphoneos arm64) #{device_lib_phrase} and stage under #{vendor_rel} (env: IOS_MIN)"
        task lib: :setup do
          stage_libmruby("r2p2-picoruby-ios-#{name}-device.rb", "ios-#{name}-device", vendor)
        end

        desc "Build the #{label} app, signed, for the connected iOS device"
        task :build do
          device_build(proj, scheme, device_derived, archs: "arm64")
        end

        desc "Link the #{label} app for a generic iOS device without signing (no device needed)"
        task :check do
          device_check_build(proj, scheme, device_derived, archs: "arm64")
        end

        desc "Install and launch the #{label} app on the connected iOS device"
        task :run do
          app = built_app(device_derived, "*-iphoneos", scheme, "ios:#{name}:device:build")
          device_install_launch(/iPhone|iPad/, "iOS device", app, bundle)
        end

        desc "Full #{label} device pipeline: lib -> gen -> build -> run (needs a connected, signed device)"
        task all: [:lib, "ios:#{name}:gen", :build, :run]
      end
    end
  end
end

# golden: substring `ios:<name>:observe` requires in the console-pty output of a
# launch (each example's VMExecutor.swift NSLogs "[<Label>] VM opened" after
# vm_open; repl prints its default snippet's result).
IOS_EXAMPLES = [
  { name: "repl",      label: "PicoRuby Runner",    dir: "repl",
    scheme: "PicoRubyRunner",    lib_phrase: "WITH the full-REPL gembox",
    golden: "parity: ALL OK" },
  { name: "vperiph",   label: "Virtual Peripheral", dir: "virtual-peripheral",
    scheme: "VirtualPeripheral", lib_phrase: "WITH picoruby-ble + Darwin port",
    golden: "[VirtualPeripheral] VM opened" },
  { name: "torch",     label: "Torch",              dir: "iphone-torch",
    scheme: "Torch",             lib_phrase: "WITH picoruby-iphone-torch",
    golden: "torch: blinking every 0.5s", launch_args: ["--autorun"] },
  { name: "tiltsynth", label: "TiltSynth",          dir: "tilt-synth",
    scheme: "TiltSynth",         lib_phrase: "WITH the tilt-synth gems",
    golden: "[TiltSynth] VM opened" },
  { name: "net",       label: "Networking",         dir: "networking",
    scheme: "Networking",        lib_phrase: "WITH picoruby-net-http (mbedTLS)",
    device_lib_phrase: "WITH picoruby-net-http",
    golden: "handshake OK" },   # app.rb auto-fetches once at boot (VMExecutor.swift)
]

IOS_EXAMPLES.each { |example| define_ios_example(**example) }

# Bare ios:{lib,gen,build,run,all} and ios:device:* are aliases of ios:repl:* —
# repl is the entry-point example `rake ios` builds. No desc on purpose, so
# `rake -T` lists each pipeline once, under its example name.
namespace :ios do
  task lib: "ios:repl:lib"
  task gen: "ios:repl:gen"
  task build: "ios:repl:build"
  task run: "ios:repl:run"
  task all: "ios:repl:all"

  namespace :device do
    task lib: "ios:repl:device:lib"
    task build: "ios:repl:device:build"
    task run: "ios:repl:device:run"
    task all: "ios:repl:device:all"
  end

  namespace :repl do
    namespace :mac do
      repl_dir = File.join(ROOT, "examples", "ios", "repl")
      derived = File.join(ROOT, "build", "ios-repl-catalyst-app")

      # Its own Vendor dir: project.yml links it only for the macosx SDK, so the
      # Catalyst archive never takes the place of the Simulator or device one.
      desc "Cross-build libmruby.a (Mac Catalyst arm64) for the PicoRuby Runner and stage under examples/ios/repl/Vendor-catalyst (env: IOS_MIN)"
      task lib: :setup do
        stage_libmruby("r2p2-picoruby-ios-repl-catalyst.rb", "ios-repl-catalyst",
                       File.join(repl_dir, "Vendor-catalyst"))
      end

      desc "Build the PicoRuby Runner for this Mac (Mac Catalyst), signed to run locally (no Apple ID needed)"
      task :build do
        catalyst_build(File.join(repl_dir, "PicoRubyRunner.xcodeproj"), "PicoRubyRunner", derived)
      end

      desc "Launch the Mac Catalyst PicoRuby Runner (env: APP_LAUNCH_ARGS, e.g. --perl)"
      task :run do
        app = built_app(derived, "*-maccatalyst", "PicoRubyRunner", "ios:repl:mac:build")
        args = Shellwords.split(ENV["APP_LAUNCH_ARGS"].to_s)
        sh "open -n #{app.shellescape}#{args.empty? ? "" : " --args #{args.shelljoin}"}"
      end

      desc "Full Mac pipeline: mac:lib -> gen -> mac:build -> mac:run"
      task all: [:lib, "ios:repl:gen", :build, :run]
    end
  end

  namespace :vperiph do
    desc "Build+run the macOS BLE central helper (scan PBLE-TEST, connect, write WRITE_HEX, read/subscribe) to exercise the peripheral from the Mac"
    task :write do
      src = File.join(ROOT, "examples", "ios", "virtual-peripheral", "tools", "ble_write.swift")
      bin = File.join(ROOT, "build", "ble_write")
      sh "swiftc -O #{src.shellescape} -o #{bin.shellescape}"
      # WRITE_HEX / TARGET_NAME / APP_SERVICES pass through the environment.
      sh bin.shellescape
    end
  end
end

namespace :watchos do
  namespace :led do
    watch_dir            = File.join(ROOT, "examples", "watchos", "led-toggle")
    watch_proj           = File.join(watch_dir, "WatchLEDToggle.xcodeproj")
    watch_bundle         = "com.bash0c7.picoruby.WatchLEDToggle"
    watch_vendor         = File.join(watch_dir, "Vendor")
    watch_derived        = File.join(ROOT, "build", "watchos-app")
    watch_device_derived = File.join(ROOT, "build", "watchos-app-device")

    desc "Cross-build libmruby.a for watchOS Simulator and stage under examples/watchos/led-toggle/Vendor (env: WATCHOS_MIN)"
    task lib: :setup do
      stage_libmruby("r2p2-picoruby-watchos-sim.rb", "watchos-sim", watch_vendor)
    end

    desc "Generate the Watch LED Toggle Xcode project from project.yml"
    task :gen do
      sh "cd #{watch_dir.shellescape} && xcodegen generate"
    end

    desc "Build the Watch LED Toggle app for the watchOS Simulator"
    task :build do
      sim_build(watch_proj, "WatchLEDToggle", watch_derived,
                platform: "watchOS Simulator", exclude_x86_64: false)
    end

    desc "Boot a watchOS simulator, install, and launch the Watch LED Toggle app"
    task :run do
      app = built_app(watch_derived, "*-watchsimulator", "WatchLEDToggle", "watchos:led:build")
      sim_install_launch("Apple Watch", app, watch_bundle)
    end

    desc "Full Watch pipeline: lib -> gen -> build -> run"
    task all: [:lib, :gen, :build, :run]

    desc "Observe the Watch LED Toggle launch N times on a watchOS Simulator, classifying OK/CRASH (env: OBSERVE_N default 5)"
    task :observe do
      app = built_app(watch_derived, "*-watchsimulator", "WatchLEDToggle", "watchos:led:build")
      observe("led", app, watch_bundle, golden: "[WatchLEDToggle] VM opened", device_label: "Apple Watch")
    end

    namespace :device do
      desc "Cross-build libmruby.a for watchOS device (arm64_32) and stage under examples/watchos/led-toggle/Vendor (env: WATCHOS_MIN)"
      task lib: :setup do
        stage_libmruby("r2p2-picoruby-watchos-device.rb", "watchos-device", watch_vendor) do
          sh "ruby #{File.join(ROOT, "build_config", "recompile_arm64_32.rb").shellescape} " \
             "watchos-device r2p2-picoruby-watchos-device.rb"
        end
      end

      desc "Build the Watch LED Toggle app, signed, for the connected Apple Watch"
      task :build do
        device_build(watch_proj, "WatchLEDToggle", watch_device_derived,
                     archs: "arm64_32", platform: "watchOS")
      end

      desc "Link the Watch LED Toggle app for a generic watchOS device without signing (no watch needed)"
      task :check do
        device_check_build(watch_proj, "WatchLEDToggle", watch_device_derived,
                           archs: "arm64_32", platform: "watchOS")
      end

      desc "Install and launch the Watch LED Toggle app on the connected Apple Watch"
      task :run do
        app = built_app(watch_device_derived, "*-watchos", "WatchLEDToggle", "watchos:led:device:build")
        device_install_launch(/Watch/, "Apple Watch", app, watch_bundle)
      end

      desc "Full Watch device pipeline: lib -> gen -> build -> run (needs a connected, signed Apple Watch)"
      task all: [:lib, "watchos:led:gen", :build, :run]
    end
  end
end

EXTERNAL_APP_ENV = %w[APP_DIR APP_NAME APP_SCHEME APP_BUNDLE MRUBY_CONFIG MRUBY_CONFIG_DEVICE].freeze
EXTERNAL_APP_ABSOLUTE = %w[APP_DIR MRUBY_CONFIG MRUBY_CONFIG_DEVICE].freeze

def app_env(*names)
  names.map do |n|
    v = ENV[n].to_s
    abort "#{n} is not set (external app env: #{EXTERNAL_APP_ENV.join(' ')})" if v.empty?
    abort "#{n} must be an absolute path: #{v}" if EXTERNAL_APP_ABSOLUTE.include?(n) && !v.start_with?("/")
    v
  end
end

def external_app(platform)
  dir, name, scheme, bundle = app_env("APP_DIR", "APP_NAME", "APP_SCHEME", "APP_BUNDLE")
  {
    dir: dir, name: name, scheme: scheme, bundle: bundle,
    proj: File.join(dir, "#{scheme}.xcodeproj"),
    vendor: File.join(dir, "Vendor"),
    sim_build: "#{platform}-#{name}-sim",
    device_build: "#{platform}-#{name}-device",
    derived: File.join(BUILD_DIR, "#{platform}-#{name}-app"),
    device_derived: File.join(BUILD_DIR, "#{platform}-#{name}-app-device"),
  }
end

def external_app_gen(platform)
  a = external_app(platform)
  sh({ "R2P2_DARWIN" => ROOT }, "cd #{a[:dir].shellescape} && xcodegen generate")
end

def external_app_launch_opts
  {
    launch_args: Shellwords.split(ENV["APP_LAUNCH_ARGS"].to_s),
    terminate_existing: ENV["APP_CONSOLE"] == "1",
  }
end

EXTERNAL_APP_ENV_DESC = "env: APP_DIR APP_NAME APP_SCHEME APP_BUNDLE"

namespace :ios do
  namespace :app do
    desc "Cross-build libmruby.a (Simulator) from MRUBY_CONFIG and stage under $APP_DIR/Vendor (#{EXTERNAL_APP_ENV_DESC} MRUBY_CONFIG, IOS_MIN)"
    task lib: :setup do
      a = external_app("ios")
      cfg, = app_env("MRUBY_CONFIG")
      stage_libmruby(cfg, a[:sim_build], a[:vendor])
    end

    desc "Generate the external app's Xcode project from $APP_DIR/project.yml, with R2P2_DARWIN set (#{EXTERNAL_APP_ENV_DESC})"
    task :gen do
      external_app_gen("ios")
    end

    desc "Build the external app for the iOS Simulator (#{EXTERNAL_APP_ENV_DESC})"
    task :build do
      a = external_app("ios")
      sim_build(a[:proj], a[:scheme], a[:derived])
    end

    desc "Boot a simulator, install, and launch the external app (#{EXTERNAL_APP_ENV_DESC})"
    task :run do
      a = external_app("ios")
      app = built_app(a[:derived], "*-iphonesimulator", a[:scheme], "ios:app:build")
      sim_install_launch("iPhone", app, a[:bundle])
    end

    desc "Full external app Simulator pipeline: lib -> gen -> build -> run (#{EXTERNAL_APP_ENV_DESC} MRUBY_CONFIG)"
    task all: [:lib, :gen, :build, :run]

    desc "Observe the external app launch N times on a frozen Simulator (#{EXTERNAL_APP_ENV_DESC} APP_GOLDEN, SIM_UDID, OBSERVE_N)"
    task :observe do
      a = external_app("ios")
      golden, = app_env("APP_GOLDEN")
      app = built_app(a[:derived], "*-iphonesimulator", a[:scheme], "ios:app:build")
      observe(a[:name], app, a[:bundle], golden: golden, launch_args: external_app_launch_opts[:launch_args])
    end

    namespace :device do
      desc "Cross-build libmruby.a (iphoneos arm64) from MRUBY_CONFIG_DEVICE and stage under $APP_DIR/Vendor (#{EXTERNAL_APP_ENV_DESC} MRUBY_CONFIG_DEVICE, IOS_MIN)"
      task lib: :setup do
        a = external_app("ios")
        cfg, = app_env("MRUBY_CONFIG_DEVICE")
        stage_libmruby(cfg, a[:device_build], a[:vendor])
      end

      desc "Build the external app, signed, for the connected iOS device (#{EXTERNAL_APP_ENV_DESC})"
      task :build do
        a = external_app("ios")
        device_build(a[:proj], a[:scheme], a[:device_derived], archs: "arm64")
      end

      desc "Link the external app for a generic iOS device without signing (#{EXTERNAL_APP_ENV_DESC})"
      task :check do
        a = external_app("ios")
        device_check_build(a[:proj], a[:scheme], a[:device_derived], archs: "arm64")
      end

      desc "Install and launch the external app on the connected iOS device (#{EXTERNAL_APP_ENV_DESC}, APP_LAUNCH_ARGS, APP_CONSOLE=1)"
      task :run do
        a = external_app("ios")
        app = built_app(a[:device_derived], "*-iphoneos", a[:scheme], "ios:app:device:build")
        device_install_launch(/iPhone|iPad/, "iOS device", app, a[:bundle], **external_app_launch_opts)
      end

      desc "Full external app device pipeline: lib -> gen -> build -> run (#{EXTERNAL_APP_ENV_DESC} MRUBY_CONFIG_DEVICE)"
      task all: [:lib, "ios:app:gen", :build, :run]
    end
  end
end

namespace :watchos do
  namespace :app do
    desc "Cross-build libmruby.a for watchOS Simulator from MRUBY_CONFIG and stage under $APP_DIR/Vendor (#{EXTERNAL_APP_ENV_DESC} MRUBY_CONFIG, WATCHOS_MIN)"
    task lib: :setup do
      a = external_app("watchos")
      cfg, = app_env("MRUBY_CONFIG")
      stage_libmruby(cfg, a[:sim_build], a[:vendor])
    end

    desc "Generate the external watch app's Xcode project from $APP_DIR/project.yml, with R2P2_DARWIN set (#{EXTERNAL_APP_ENV_DESC})"
    task :gen do
      external_app_gen("watchos")
    end

    desc "Build the external watch app for the watchOS Simulator (#{EXTERNAL_APP_ENV_DESC})"
    task :build do
      a = external_app("watchos")
      sim_build(a[:proj], a[:scheme], a[:derived], platform: "watchOS Simulator", exclude_x86_64: false)
    end

    desc "Boot a watchOS simulator, install, and launch the external watch app (#{EXTERNAL_APP_ENV_DESC})"
    task :run do
      a = external_app("watchos")
      app = built_app(a[:derived], "*-watchsimulator", a[:scheme], "watchos:app:build")
      sim_install_launch("Apple Watch", app, a[:bundle])
    end

    desc "Full external watch app Simulator pipeline: lib -> gen -> build -> run (#{EXTERNAL_APP_ENV_DESC} MRUBY_CONFIG)"
    task all: [:lib, :gen, :build, :run]

    namespace :device do
      desc "Cross-build libmruby.a for watchOS device (arm64_32) from MRUBY_CONFIG_DEVICE and stage under $APP_DIR/Vendor (#{EXTERNAL_APP_ENV_DESC} MRUBY_CONFIG_DEVICE, WATCHOS_MIN)"
      task lib: :setup do
        a = external_app("watchos")
        cfg, = app_env("MRUBY_CONFIG_DEVICE")
        stage_libmruby(cfg, a[:device_build], a[:vendor]) do
          sh "ruby #{File.join(ROOT, "build_config", "recompile_arm64_32.rb").shellescape} " \
             "#{a[:device_build].shellescape} #{cfg.shellescape}"
        end
      end

      desc "Build the external watch app, signed, for the connected Apple Watch (#{EXTERNAL_APP_ENV_DESC})"
      task :build do
        a = external_app("watchos")
        device_build(a[:proj], a[:scheme], a[:device_derived], archs: "arm64_32", platform: "watchOS")
      end

      desc "Link the external watch app for a generic watchOS device without signing (#{EXTERNAL_APP_ENV_DESC})"
      task :check do
        a = external_app("watchos")
        device_check_build(a[:proj], a[:scheme], a[:device_derived], archs: "arm64_32", platform: "watchOS")
      end

      desc "Install and launch the external watch app on the connected Apple Watch (#{EXTERNAL_APP_ENV_DESC}, APP_LAUNCH_ARGS, APP_CONSOLE=1)"
      task :run do
        a = external_app("watchos")
        app = built_app(a[:device_derived], "*-watchos", a[:scheme], "watchos:app:device:build")
        device_install_launch(/Watch/, "Apple Watch", app, a[:bundle], **external_app_launch_opts)
      end

      desc "Full external watch app device pipeline: lib -> gen -> build -> run (#{EXTERNAL_APP_ENV_DESC} MRUBY_CONFIG_DEVICE)"
      task all: [:lib, "watchos:app:gen", :build, :run]
    end
  end
end

desc "Build and launch the repl example on the iOS Simulator (same as ios:repl:all)"
task ios: "ios:all"

desc "Default: rake ios"
task default: :ios

namespace :host do
  desc "Host build of picoruby (for the bridge smoke test)"
  task lib: :setup do
    host_mruby_build(host_env(SMOKE_CONFIG), SMOKE_CONFIG)
  end
end

# Content hash of a static archive's members, ignoring `ar` header metadata
# (mtime/uid/gid) that varies build-to-build even when the compiled code is
# identical. Used by determinism:ios:repl so the gate reflects real code/input
# drift instead of archive-header noise.
def libmruby_content_hash(lib)
  require "tmpdir"
  Dir.mktmpdir do |d|
    sh "cd #{d.shellescape} && ar x #{lib.shellescape}"
    members = Dir.glob(File.join(d, "*")).sort
    Digest::SHA256.hexdigest(
      members.map { |f| "#{File.basename(f)}:#{Digest::SHA256.file(f).hexdigest}" }.join("\n")
    )
  end
end

# Deterministic-build verification: the same (commit, build_config, vendor tree)
# must produce libmruby.a with byte-identical object content. Guards against
# the "100KB drift" where an unnoticed input change silently altered the
# archive; hashes extracted members rather than the raw .a so `ar` header
# timestamps/uid/gid (which vary every build regardless of code) don't cause
# false positives.
namespace :determinism do
  namespace :ios do
    desc "Verify ios-repl libmruby.a has byte-identical object content across two clean builds"
    task :repl do
      lib = File.join(BUILD_DIR, "ios-repl-sim", "lib", "libmruby.a")
      hashes = (1..2).map do |i|
        rm_rf File.join(BUILD_DIR, "ios-repl-sim")
        Rake::Task["setup"].reenable
        Rake::Task["ios:repl:lib"].reenable
        Rake::Task["ios:repl:lib"].invoke
        h = libmruby_content_hash(lib)
        puts "build #{i}: #{h}"
        h
      end
      if hashes.uniq.size == 1
        puts "DETERMINISTIC ok: #{hashes.first}"
      else
        abort "NON-DETERMINISTIC: #{hashes.inspect} — investigate embedded timestamps/paths/ar ordering"
      end
    end
  end
end

# ---- regression sweep -------------------------------------------------------
#
# Every example, in one command. The iOS half is derived from IOS_EXAMPLES, so a
# new iOS example joins the sweep by being declared there. The watchOS
# namespaces are written out by hand in this file, so they are listed by hand
# here too — add a watchOS example and this list is the one place to extend.
EXAMPLE_DIRS = IOS_EXAMPLES.to_h { |e| ["ios:#{e[:name]}", File.join(ROOT, "examples", "ios", e[:dir])] }
                           .merge("watchos:led" => File.join(ROOT, "examples", "watchos", "led-toggle"))
REGRESSION_EXAMPLES = EXAMPLE_DIRS.keys

REGRESS_LOG_DIR = File.join(BUILD_DIR, "regress")


def regress_step(name, cmd, env: {}, lock: nil, deps: [], after: [])
  Regress::Step.new(name: name, cmd: cmd, env: env, lock: lock, deps: deps, after: after)
end

def rake_step(task, name: task, env: {}, deps: [], after: [])
  lock = if task.end_with?(":lib") || %w[smoke smoke:ppism smoke:r2p macos:build macos:test].include?(task)
           :mruby
         elsif task.end_with?(":build", ":check")
           :xcode
         elsif task.end_with?(":observe")
           task.start_with?("watchos:") ? :watch_sim : :sim
         end
  regress_step(name, ["rake", task], env: env, lock: lock, deps: deps, after: after)
end

def chain(steps)
  steps.each_cons(2) { |a, b| b.deps += [a.name] }
  steps
end

def ruby_test_steps(*dirs)
  dirs.flat_map { |d| Dir.glob(File.join(d, "**", "test_*.rb")) }.sort.map do |t|
    regress_step(t.sub("#{ROOT}/", ""), [RbConfig.ruby, t])
  end
end

def unit_steps
  ruby_tests = ruby_test_steps(File.join(ROOT, "examples"), File.join(ROOT, "rakelib"))
  abort "no examples/**/test_*.rb found — the glob or the example layout moved" if ruby_tests.empty?
  ble_cfg = File.join(ROOT, "build_config", "r2p2-picoruby-darwin-ble.rb")
  ble_build = rake_step("macos:build", name: "macos:build[ble]", env: { "MRUBY_CONFIG" => ble_cfg })
  ble_tests = Dir.glob(File.join(ROOT, "mrbgems", "*", "test", "*_contract_test.rb")).sort.map do |t|
    regress_step(t.sub("#{ROOT}/", ""), [macos_bin("picoruby", ble_cfg), t], deps: [ble_build.name])
  end
  swift = Dir.glob(File.join(ROOT, "mrbgems", "*", "ext", "Tests")).sort.map do |dir|
    pkg = File.dirname(dir)
    regress_step("swift test #{pkg.sub("#{ROOT}/", "")}", ["swift", "test", "--parallel", "--package-path", pkg])
  end
  ruby_tests + swift +
    [rake_step("smoke"), rake_step("smoke:ppism"), rake_step("smoke:r2p"),
     rake_step("macos:test", env: { "MRUBY_CONFIG" => DEFAULT_HOST_CONFIG }), ble_build] +
    ble_tests
end

def example_steps(ns, device: true, sim: true, observe: Rake::Task.task_defined?("#{ns}:observe"))
  gen = rake_step("#{ns}:gen")
  dev = device ? chain([rake_step("#{ns}:device:lib", deps: [gen.name]), rake_step("#{ns}:device:check")]) : []
  sim_tasks = ["#{ns}:lib", "#{ns}:build"]
  sim_tasks << "#{ns}:observe" if observe
  sims = sim ? chain([rake_step(sim_tasks[0], deps: [gen.name], after: dev.map(&:name)),
                      *sim_tasks.drop(1).map { |t| rake_step(t) }]) : []
  [gen, *dev, *sims]
end

def regress(steps)
  run = Regress.run(steps, root: ROOT, log_dir: REGRESS_LOG_DIR, base_sim: -> { observe_iphone_sim })
  abort "regress interrupted" if run[:interrupted]
  bad = run[:results].reject { |_, r| r == :pass }.keys
  abort "regression failed: #{bad.join(', ')}" unless bad.empty?
end

namespace :regress do
  desc "Host-only checks, in parallel: every test_*.rb, the Swift package tests, the bridge smoke test, the Perl and Ruby -> Perl smoke tests, macos:test, and the BLE decoder contract tests (no Xcode, no Simulator)"
  task :unit do
    regress(unit_steps)
  end

  desc "Link every example for a real device without signing (no device needed)"
  task :device do
    regress(REGRESSION_EXAMPLES.flat_map { |ns| example_steps(ns, sim: false) })
  end

  desc "Build every example for the Simulator and observe its launch (env: SIM_SLOTS)"
  task :sim do
    regress(REGRESSION_EXAMPLES.flat_map { |ns| example_steps(ns, device: false) })
  end

  desc "Link, build and observe ONE example (env: EXAMPLE=ios:torch) — the unit the CI regression matrix fans out over"
  task :one do
    ns = ENV["EXAMPLE"].to_s
    unless REGRESSION_EXAMPLES.include?(ns)
      abort "EXAMPLE=#{ns.inspect} is not one of: #{REGRESSION_EXAMPLES.join(', ')}"
    end
    regress(example_steps(ns))
  end

  desc "Shut down and delete the #{Regress::SIM_PREFIX}* Simulators a killed regress left behind"
  task :clean_sims do
    Regress.delete_sims
  end

  # Emits the example list as JSON so .github/workflows/regression.yml can build
  # its matrix from it. Keeps IOS_EXAMPLES the single place an example is
  # declared — a new example joins CI without anyone editing the workflow.
  # No desc: it is plumbing, not something to run by hand.
  task :examples do
    require "json"
    puts JSON.generate(REGRESSION_EXAMPLES)
  end
end

desc "Full regression in one parallel run: the regress:unit checks, and per example the device link check, the Simulator build and observe (env: SIM_SLOTS)"
task :regress do
  regress(unit_steps + REGRESSION_EXAMPLES.flat_map { |ns| example_steps(ns) })
end

EXAMPLE_DIRS.each do |ns, dir|
  desc "Verify #{ns} in one parallel run: its test_*.rb, the device link check, the Simulator build and observe"
  task "#{ns}:verify" do
    regress(ruby_test_steps(dir) + example_steps(ns))
  end
end

%w[ios watchos].each do |platform|
  desc "Verify the external app in one parallel run: $APP_DIR's test_*.rb, the device link check, the Simulator build#{platform == "ios" ? ", and observe when APP_GOLDEN is set" : ""} (#{EXTERNAL_APP_ENV_DESC} MRUBY_CONFIG MRUBY_CONFIG_DEVICE)"
  task "#{platform}:app:verify" do
    dir, = app_env("APP_DIR")
    regress(ruby_test_steps(dir) + example_steps("#{platform}:app", observe: platform == "ios" && ENV.key?("APP_GOLDEN")))
  end
end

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

desc "Remove build output and every example's staged Vendor (keeps vendor/picoruby)"
task :clean do
  rm_rf BUILD_DIR
  Dir.glob(File.join(ROOT, "examples", "*", "*", "Vendor")).each { |dir| rm_rf dir }
end

desc "Remove build output and vendor/picoruby"
task clobber: :clean do
  rm_rf PICORUBY_SRC
end
