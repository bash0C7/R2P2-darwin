# The regression sweep (regress:...): every example and test, in one run.
# Read by the Rakefile, in its order.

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
  lock = if task.end_with?(":lib") || %w[smoke smoke:ppism smoke:r2p smoke:ppism_probes macos:build macos:test].include?(task)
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
    [rake_step("smoke"), rake_step("smoke:ppism"), rake_step("smoke:r2p"), rake_step("smoke:ppism_probes"),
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
