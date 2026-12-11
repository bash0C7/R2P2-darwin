# Xcode builds of the apps and launching them on a Simulator, a device or this
# Mac, and the observe runs that compare an app's log with its golden output.
# Read by the Rakefile, in its order.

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

# Launch `app` on the frozen Simulator once (OBSERVE_N repeats it) and
# classify the run OK or CRASH. `xcrun simctl launch --console-pty` is the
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
# With OBSERVE_N above 1, runs that disagree abort. Repeating is no proof that a
# memory bug is gone: the heap layout moves with every change. Raw logs land in build/observe/<name>_run<i>.txt; the first OK run's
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
  n    = Integer(ENV["OBSERVE_N"] || 1)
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
