require "etc"
require "fileutils"
require "json"

module Regress
  Step = Struct.new(:name, :cmd, :env, :lock, :deps, :after, keyword_init: true)
  LOCKS = { mruby: 1, xcode: 2, sim: 1, watch_sim: 1 }.freeze
  SIM_PREFIX = "r2p2-observe-"

  def self.simulators
    JSON.parse(IO.popen(%w[xcrun simctl list devices -j], &:read))["devices"].flat_map do |runtime, devices|
      devices.map { |d| d.merge("runtime" => runtime) }
    end
  end

  def self.delete_sims
    simulators.select { |d| d["name"].start_with?(SIM_PREFIX) }.each do |d|
      system("xcrun", "simctl", "shutdown", d["udid"], err: File::NULL)
      system("xcrun", "simctl", "delete", d["udid"]) or warn "regress: could not delete Simulator #{d["udid"]}"
    end
  end

  def self.sim_slots(observes, env: ENV, cores: Etc.nprocessors, memory: nil)
    slots = if env["SIM_SLOTS"]
              Integer(env["SIM_SLOTS"])
            else
              memory ||= IO.popen(%w[sysctl -n hw.memsize], &:read).to_i
              [cores / 2, memory / (4 * 1024**3)].min
            end
    [slots, observes].min.clamp(1..)
  end

  def self.create_sims(base, count)
    dev = simulators.find { |d| d["udid"] == base } or raise "regress: Simulator #{base} not found"
    (1..count).map do |i|
      name = "#{SIM_PREFIX}#{i}"
      udid = IO.popen(["xcrun", "simctl", "create", name, dev["deviceTypeIdentifier"], dev["runtime"]], &:read).strip
      raise "regress: simctl create #{name} failed" unless $?.success?
      system("xcrun", "simctl", "boot", udid) or raise "regress: simctl boot #{name} failed"
      udid
    end
  end

  def self.log_path(log_dir, name)
    File.join(log_dir, "#{name.gsub(/[^\w.\[\]-]/, '_')}.log")
  end

  def self.run(steps, root:, log_dir:, base_sim:, out: $stdout, signals: %w[INT TERM])
    unknown = steps.flat_map { |s| s.deps + s.after }.uniq - steps.map(&:name)
    raise ArgumentError, "regress: steps wait on steps that are not in the run: #{unknown.join(', ')}" unless unknown.empty?
    FileUtils.mkdir_p(log_dir)
    started = Time.now
    results = {}
    pending = steps.dup
    running = 0
    in_use = Hash.new(0)
    limits = LOCKS.dup
    lock = Mutex.new
    done = ConditionVariable.new
    report = ->(status, name, secs) { out.puts format("%-4s %7s  %s", status, secs ? format("%.1fs", secs) : "", name); out.flush }
    children = {}
    stopping = false
    sims = nil
    made_sims = false
    previous_traps = signals.to_h do |sig|
      [sig, trap(sig) do
        stopping = true
        children.each_value do |pid|
          Process.kill("TERM", -pid)
        rescue Errno::ESRCH
          next
        end
      end]
    end

    begin
      observes = steps.count { |s| s.lock == :sim }
      slots = sim_slots(observes)
      if slots > 1
        delete_sims
        made_sims = true
        base = base_sim.call
        sims = [base] + create_sims(base, slots - 1)
        limits[:sim] = slots
        out.puts "regress: #{observes} iPhone observes on #{slots} Simulators: #{sims.join(", ")}"
      end

      lock.synchronize do
        until pending.empty? && running.zero?
          if stopping
            pending.each { |s| results[s.name] = :skip; report.("SKIP", s.name, nil) }
            pending.clear
          end
          loop do
            blocked = pending.select { |s| s.deps.any? { |d| results.key?(d) && results[d] != :pass } }
            break if blocked.empty?
            blocked.each { |s| results[s.name] = :skip; pending.delete(s); report.("SKIP", s.name, nil) }
          end
          ready = pending.select { |s| s.deps.all? { |d| results[d] == :pass } && s.after.all? { |a| results.key?(a) } }
          ready.each do |s|
            next if s.lock && in_use[s.lock] >= limits[s.lock]
            pending.delete(s)
            in_use[s.lock] += 1 if s.lock
            running += 1
            env = sims && s.lock == :sim ? s.env.merge("SIM_UDID" => sims.shift) : s.env
            Thread.new do
              t0 = Time.now
              ok = false
              log = log_path(log_dir, s.name)
              begin
                pid = Process.spawn(env, *s.cmd, chdir: root, out: log, err: [:child, :out], pgroup: true)
                lock.synchronize { children[s.name] = pid }
                Process.kill("TERM", -pid) if stopping
                ok = Process.wait2(pid).last.success?
              rescue SystemCallError => e
                File.write(log, "#{e.class}: #{e.message}\n")
              ensure
                lock.synchronize do
                  children.delete(s.name)
                  sims << env["SIM_UDID"] if sims && s.lock == :sim
                  results[s.name] = ok ? :pass : :fail
                  in_use[s.lock] -= 1 if s.lock
                  running -= 1
                  done.signal
                  report.(ok ? "PASS" : "FAIL", s.name, Time.now - t0)
                end
              end
            end
          end
          done.wait(lock) unless pending.empty? && running.zero?
        end
      end
    ensure
      delete_sims if made_sims
      previous_traps.each { |sig, handler| trap(sig, handler) }
    end

    results.select { |_, r| r == :fail }.each_key do |name|
      log = log_path(log_dir, name)
      out.puts "\n===== #{name} FAILED — last 30 lines of #{log} ====="
      out.puts File.exist?(log) ? File.readlines(log).last(30).join : "(no log)"
    end
    out.puts format("\n%d/%d passed in %.1fs", results.count { |_, r| r == :pass }, results.size, Time.now - started)
    { results: results, interrupted: stopping }
  end
end
