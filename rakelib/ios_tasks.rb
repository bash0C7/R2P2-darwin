# check / setup / refresh, and the tasks of every iOS example and of an
# external app (ios:<name>:..., app:...).
# Read by the Rakefile, in its order.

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
