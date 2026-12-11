require "tmpdir"
require_relative "picorake_source"

PICORAKE_SEED = File.join(ROOT, "examples", "ios", "repl", "Resources", "app_rakefile.rb")

# The lines of `text` that `want` names, in order: each must come after the
# one before it. Returns the first that is missing (or out of order), or nil.
def missing_in_order(text, want)
  at = 0
  want.each do |line|
    found = text.index(line, at)
    return line unless found
    at = found + line.size
  end
  nil
end

namespace :smoke do
  desc "Run Rakefiles through PicorakeRepl and repl_eval on the host twin of the iOS REPL build (env: PPISM_DIR)"
  task picorake: :setup do
    cfg = File.join(ROOT, "build_config", "r2p2-picoruby-host-ppism.rb")
    host_mruby_build(host_env(cfg), cfg)
    # Under build/, not /tmp: other checkouts link their own CLI at the /tmp path.
    cli = File.join(BUILD_DIR, "picoruby_repl_eval_picorake")
    link_bridge(cfg, "repl_eval_cli.c", cli)

    failures = []
    run = lambda do |rakefile, dir, args|
      path = File.join(File.dirname(dir), "picorake_case.rb")
      File.write(path, PicorakeSource.wrap(rakefile, dir, args))
      `#{cli.shellescape} #{path.shellescape} </dev/null`
    end
    check = lambda do |label, got, want: [], absent: [], once: []|
      gap = missing_in_order(got, want)
      extra = absent.find { |line| got.include?(line) }
      twice = once.find { |line| got.scan(line).size != 1 }
      ok = gap.nil? && extra.nil? && twice.nil?
      failures << label unless ok
      puts "#{ok ? "PASS" : "FAIL"} #{label}"
      puts "  missing: #{gap.inspect}" if gap
      puts "  unexpected: #{extra.inspect}" if extra
      puts "  not exactly once: #{twice.inspect}" if twice
      puts got.gsub(/^/, "  | ") unless ok
    end
    seed = File.read(PICORAKE_SEED)

    Dir.mktmpdir do |tmp|
      dir = File.join(tmp, "work")
      first = run.call(seed, dir, "")
      check.call("seed: -T lists the described tasks", first,
                 want: ["$ picorake -T\n", "picorake default", "picorake talk:greet[place]"])
      check.call("seed: -n shows the run order without running", first,
                 want: ["$ picorake -n\n", "** Execute (dry run) ruby\n", "** Execute (dry run) perl\n",
                        "** Execute (dry run) hello.txt\n", "** Execute (dry run) talk:greet\n",
                        "** Execute (dry run) default\n", "$ picorake\n"])
      check.call("seed: tasks run once each, prerequisites first", first,
                 want: ["$ picorake\n", "Ruby: Hello from mruby\n", "Perl: Hello from Perl 42\n",
                        "File: wrote hello.txt\n", "Rake: Hello, Kanagawa.pm!\n"],
                 absent: ["picorake aborted!"], once: ["Ruby: Hello from mruby\n"])
      second = run.call(seed, dir, "")
      check.call("seed: a second Run leaves the up-to-date file task out", second,
                 want: ["Perl: Hello from Perl 42\n", "Rake: Hello, Kanagawa.pm!\n"],
                 absent: ["File: wrote hello.txt", "** Execute (dry run) hello.txt"])
    end

    Dir.mktmpdir do |tmp|
      dir = File.join(tmp, "work")
      seed_run = ->(args) { run.call(seed, dir, args) }
      check.call("args: a task argument reaches the task", seed_run.call("talk:greet[iPhone]"),
                 want: ["$ picorake talk:greet[iPhone]\n", "Rake: Hello, iPhone!\n"],
                 absent: ["Ruby: Hello"])
      check.call("args: -n alone runs only the dry run", seed_run.call("-n perl"),
                 want: ["$ picorake -n perl\n", "** Execute (dry run) ruby\n", "** Execute (dry run) perl\n"],
                 absent: ["$ picorake -T", "Perl: Hello"])
      check.call("sh: iOS cannot start processes, so the task fails", seed_run.call("shell"),
                 want: ["$ picorake shell\n", "picorake aborted!\n", "sh cannot run on iOS", "uname -a"])
      check.call("unknown task: picorake says so", seed_run.call("nope"),
                 want: ["picorake aborted!\n", "Don't know how to build task 'nope'"])
    end

    abort "smoke:picorake: #{failures.size} failed: #{failures.join(", ")}" unless failures.empty?
    puts "smoke:picorake: ALL OK"
  end
end

namespace :ios do
  namespace :repl do
    desc "Observe the REPL app launched in Rake mode (--rake): the in-app Rakefile's last task greets (env: OBSERVE_N, SIM_UDID)"
    task :observe_rake do
      app = built_app(File.join(ROOT, "build", "ios-repl-app"), "*-iphonesimulator",
                      "PicoRubyRunner", "ios:repl:build")
      observe("repl-rake", app, "com.bash0c7.picoruby.PicoRubyRunner",
              golden: "Rake: Hello, Kanagawa.pm!", launch_args: ["--rake"])
    end
  end
end
