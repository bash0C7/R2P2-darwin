require "minitest/autorun"
require "rbconfig"
require "stringio"
require "tmpdir"
require_relative "regress"

class TestRegress < Minitest::Test
  BASE = "BASE-0000"
  GiB = 1024**3

  MOCK_XCRUN = <<~RUBY
    require "json"
    require "securerandom"
    state = ENV.fetch("MOCK_SIMCTL_STATE")
    File.open(ENV.fetch("MOCK_SIMCTL_LOG"), "a") { |f| f.puts ARGV.join(" ") }
    abort "mock xcrun: unexpected \#{ARGV.join(" ")}" unless ARGV[0] == "simctl"
    devices = JSON.parse(File.read(state))
    find = ->(udid) { devices.find { |d| d["udid"] == udid } or abort "mock xcrun: no device \#{udid}" }
    case ARGV[1]
    when "list"
      puts JSON.generate("devices" => devices.group_by { |d| d["runtime"] }
                                             .transform_values { |ds| ds.map { |d| d.reject { |k, _| k == "runtime" } } })
    when "create"
      udid = SecureRandom.uuid.upcase
      devices << { "udid" => udid, "name" => ARGV[2], "deviceTypeIdentifier" => ARGV[3], "runtime" => ARGV[4], "state" => "Shutdown" }
      puts udid
    when "boot" then find.(ARGV[2])["state"] = "Booted"
    when "shutdown" then find.(ARGV[2])["state"] = "Shutdown"
    when "delete" then devices.delete(find.(ARGV[2]))
    else abort "mock xcrun: unexpected \#{ARGV.join(" ")}"
    end
    File.write(state, JSON.generate(devices))
  RUBY

  STEP = <<~RUBY
    t0 = Time.now.to_f
    File.write(ARGV[0] + ".pid", Process.pid.to_s)
    sleep Float(ARGV[1])
    File.write(ARGV[0], [ENV["SIM_UDID"].to_s, t0, Time.now.to_f].join("|"))
    exit(ARGV[2] == "fail" ? 1 : 0)
  RUBY

  DRIVER = <<~RUBY
    require "json"
    require "stringio"
    regress, spec, root, base, result = ARGV
    require regress
    steps = JSON.parse(spec).map do |s|
      Regress::Step.new(name: s["name"], cmd: s["cmd"], env: {}, lock: s["lock"]&.to_sym, deps: s["deps"], after: [])
    end
    marker = proc {}
    trap("INT", marker)
    trap("TERM", marker)
    run = Regress.run(steps, root: root, log_dir: File.join(root, "logs"), base_sim: -> { base }, out: StringIO.new)
    restored = [trap("INT", "DEFAULT"), trap("TERM", "DEFAULT")].all? { |h| h.equal?(marker) }
    File.write(result, JSON.generate(results: run[:results], interrupted: run[:interrupted], restored: restored))
  RUBY

  def setup
    @dir = Dir.mktmpdir("test_regress")
    bin = File.join(@dir, "bin")
    Dir.mkdir(bin)
    File.write(File.join(bin, "xcrun"), "#!#{RbConfig.ruby}\n#{MOCK_XCRUN}")
    File.chmod(0o755, File.join(bin, "xcrun"))
    @state = File.join(@dir, "state.json")
    @log = File.join(@dir, "xcrun.log")
    File.write(@log, "")
    write_devices([
      { "udid" => BASE, "name" => "iPhone 16e", "deviceTypeIdentifier" => "iPhone-16e", "runtime" => "iOS-26-5", "state" => "Booted" },
      { "udid" => "LEFTOVER-9", "name" => "#{Regress::SIM_PREFIX}9", "deviceTypeIdentifier" => "iPhone-16e", "runtime" => "iOS-26-5", "state" => "Booted" },
    ])
    @saved_env = ENV.to_h.slice("PATH", "MOCK_SIMCTL_STATE", "MOCK_SIMCTL_LOG", "SIM_SLOTS")
    ENV["PATH"] = "#{bin}:#{ENV["PATH"]}"
    ENV["MOCK_SIMCTL_STATE"] = @state
    ENV["MOCK_SIMCTL_LOG"] = @log
  end

  def teardown
    %w[PATH MOCK_SIMCTL_STATE MOCK_SIMCTL_LOG SIM_SLOTS].each { |k| ENV[k] = @saved_env[k] }
    FileUtils.rm_rf(@dir)
  end

  def write_devices(devices)
    File.write(@state, JSON.generate(devices))
  end

  def devices
    JSON.parse(File.read(@state))
  end

  def step(name, secs: 0.3, lock: nil, deps: [], fail: false)
    Regress::Step.new(name: name, cmd: [RbConfig.ruby, "-e", STEP, record(name), secs.to_s, fail ? "fail" : "ok"],
                      env: {}, lock: lock, deps: deps, after: [])
  end

  def record(name)
    File.join(@dir, "#{name}.rec")
  end

  def recorded(name)
    udid, t0, t1 = File.read(record(name)).split("|")
    [udid, Float(t0), Float(t1)]
  end

  def run_steps(steps)
    Regress.run(steps, root: @dir, log_dir: File.join(@dir, "logs"), base_sim: -> { BASE }, out: StringIO.new, signals: [])
  end

  def run_steps_in_child(steps)
    spec = steps.map { |s| { name: s.name, cmd: s.cmd, lock: s.lock, deps: s.deps } }
    result = File.join(@dir, "result.json")
    pid = Process.spawn(RbConfig.ruby, "-e", DRIVER, File.expand_path("regress.rb", __dir__), JSON.generate(spec), @dir, BASE, result,
                        out: File::NULL, err: File.join(@dir, "driver.err"))
    [pid, result]
  end

  def wait_child(pid, limit)
    t0 = Time.now
    until (waited = Process.wait2(pid, Process::WNOHANG))
      if Time.now - t0 > limit
        Process.kill("KILL", pid)
        Process.wait(pid)
        flunk "the regress child did not exit within #{limit}s: #{File.read(File.join(@dir, "driver.err"))}"
      end
      sleep 0.05
    end
    [waited.last, Time.now - t0]
  end

  def test_slots_follow_cores_and_memory
    assert_equal 4, Regress.sim_slots(5, env: {}, cores: 8, memory: 24 * GiB)
    assert_equal 2, Regress.sim_slots(5, env: {}, cores: 8, memory: 8 * GiB)
  end

  def test_slots_never_exceed_the_observes_and_never_drop_below_one
    assert_equal 2, Regress.sim_slots(2, env: {}, cores: 16, memory: 64 * GiB)
    assert_equal 1, Regress.sim_slots(5, env: {}, cores: 1, memory: 2 * GiB)
    assert_equal 1, Regress.sim_slots(0, env: {}, cores: 8, memory: 24 * GiB)
  end

  def test_sim_slots_env_overrides_the_machine
    assert_equal 3, Regress.sim_slots(5, env: { "SIM_SLOTS" => "3" }, cores: 2, memory: 4 * GiB)
    assert_equal 1, Regress.sim_slots(5, env: { "SIM_SLOTS" => "1" }, cores: 16, memory: 64 * GiB)
  end

  def test_observes_run_in_parallel_without_sharing_a_simulator
    ENV["SIM_SLOTS"] = "2"
    names = %w[o1 o2 o3 o4]
    run = run_steps(names.map { |n| step(n, lock: :sim) })

    assert_equal names.to_h { |n| [n, :pass] }, run[:results]
    runs = names.map { |n| recorded(n) }
    udids = runs.map(&:first).uniq
    assert_equal 2, udids.size
    assert_includes udids, BASE
    runs.combination(2).each do |(u1, s1, e1), (u2, s2, e2)|
      refute_equal u1, u2, "two observes overlapped on #{u1}" if s1 < e2 && s2 < e1
    end
    assert runs.combination(2).any? { |(_, s1, e1), (_, s2, e2)| s1 < e2 && s2 < e1 }, "observes never overlapped"
  end

  def test_extra_simulators_and_leftovers_are_deleted_and_the_base_is_kept
    ENV["SIM_SLOTS"] = "3"
    run_steps(%w[o1 o2 o3].map { |n| step(n, lock: :sim) })

    assert_equal [BASE], devices.map { |d| d["udid"] }
    assert_equal "Booted", devices.first["state"]
    assert_equal 2, File.readlines(@log).grep(/\Asimctl create #{Regress::SIM_PREFIX}/).size
  end

  def test_one_observe_touches_no_simulator
    ENV["SIM_SLOTS"] = "4"
    run = run_steps([step("o1", lock: :sim), step("u1")])

    assert_equal({ "o1" => :pass, "u1" => :pass }, run[:results])
    assert_empty File.read(@log)
    assert_equal "", recorded("o1").first
    assert_equal 2, devices.size
  end

  def test_a_failure_skips_its_dependents_and_still_deletes_the_simulators
    ENV["SIM_SLOTS"] = "2"
    run = run_steps([step("o1", lock: :sim, fail: true), step("o2", lock: :sim), step("after", deps: ["o1"])])

    assert_equal({ "o1" => :fail, "o2" => :pass, "after" => :skip }, run[:results])
    refute run[:interrupted]
    assert_equal [BASE], devices.map { |d| d["udid"] }
  end

  def test_term_stops_the_children_skips_the_rest_and_deletes_the_simulators
    ENV["SIM_SLOTS"] = "2"
    pid, result = run_steps_in_child([step("long1", secs: 30, lock: :sim), step("long2", secs: 30, lock: :sim),
                                      step("after", deps: ["long1"])])
    pids = %w[long1 long2].map { |n| record(n) + ".pid" }
    t0 = Time.now
    sleep 0.05 until pids.all? { |f| File.exist?(f) } || Time.now - t0 > 10
    Process.kill("TERM", pid)
    status, secs = wait_child(pid, 10)

    assert status.success?
    assert_operator secs, :<, 5
    run = JSON.parse(File.read(result))
    assert run["interrupted"]
    assert_equal({ "long1" => "fail", "long2" => "fail", "after" => "skip" }, run["results"])
    assert run["restored"], "the handlers in place before the run were not put back"
    pids.each { |f| assert_raises(Errno::ESRCH) { Process.kill(0, Integer(File.read(f))) } }
    assert_equal [BASE], devices.map { |d| d["udid"] }
  end

  def test_a_run_without_a_signal_puts_the_handlers_back
    pid, result = run_steps_in_child([step("u1")])
    status, = wait_child(pid, 10)

    assert status.success?
    run = JSON.parse(File.read(result))
    refute run["interrupted"]
    assert run["restored"]
  end
end
