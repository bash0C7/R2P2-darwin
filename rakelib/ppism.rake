require_relative "ppism_source"

SMOKE_PPISM_CONFIG = File.join(ROOT, "build_config", "r2p2-picoruby-host-ppism.rb")

# Builds the host twin of an iOS REPL libmruby (+cfg+) and links repl_eval into
# +cli+, then returns a lambda that writes a Ruby program to +case_file+, runs
# it through the CLI (stdin closed with null_stdin: true) and returns what it
# printed.
def repl_eval_runner(cfg, cli, case_file)
  host_mruby_build(host_env(cfg), cfg)
  link_bridge(cfg, "repl_eval_cli.c", cli)
  lambda do |ruby, null_stdin: false|
    File.write(case_file, ruby)
    `#{cli.shellescape} #{case_file.shellescape}#{null_stdin ? " </dev/null" : ""}`
  end
end

namespace :smoke do
  desc "Run mruby_pl's Perl fixtures through repl_eval on a host build with picoruby-ppism, against perl's output"
  task ppism: :setup do
    run = repl_eval_runner(SMOKE_PPISM_CONFIG, "/tmp/picoruby_repl_eval_ppism", "/tmp/picoruby_ppism_case.rb")

    failures = []
    check = lambda do |label, ruby, expected|
      got = run.call(ruby)
      if ruby.start_with?("Ppism.demo")
        # demo prints "# Output", the program's output, then "# Ruby (parser)"
        # on a line of its own, adding a newline when the output lacks one.
        body = got.split("# Output\n", 2)[1]
        got = body ? body[0, body.rindex("# Ruby (") || body.size] : got
        got = got.chomp unless expected.end_with?("\n")
      end
      ok = got == expected
      failures << label unless ok
      puts "#{ok ? "PASS" : "FAIL"} #{label}"
      puts "  expected: #{expected.inspect}\n  got:      #{got.inspect}" unless ok
    end

    # repl_eval runs the program as a task; Ppism.run's eval must work there.
    check.call("nested eval", %(puts eval("1 + 2")\n), "3\n")

    fixtures = Dir.glob(File.join(PPISM_DIR, "..", "test", "fixtures", "*.pl")).sort
    abort "no fixtures under #{PPISM_DIR}/../test/fixtures" if fixtures.empty?
    fixtures.each do |pl|
      expected = `perl #{pl.shellescape}`
      %i[descent racc lrama].each do |parser|
        check.call("#{File.basename(pl)} [#{parser}]", PpismSource.wrap(File.read(pl), parser), expected)
      end
    end
    abort "smoke:ppism: #{failures.size} failed: #{failures.join(", ")}" unless failures.empty?
    puts "smoke:ppism: ALL OK"
  end
end

def capture_stdout
  require "stringio"
  saved = $stdout
  $stdout = StringIO.new
  yield
  $stdout.string
ensure
  $stdout = saved
end

namespace :smoke do
  desc "Run mruby_pl's Ruby demos through Ppism::RubyToPerl.demo and repl_eval (picoruby-ppism-r2p) on the host twin of the iOS REPL build: the Perl and the output must be CRuby's (env: PPISM_DIR)"
  task r2p: :setup do
    run = repl_eval_runner(SMOKE_PPISM_CONFIG, "/tmp/picoruby_repl_eval_ppism", "/tmp/picoruby_r2p_case.rb")
    # CRuby's demo is the answer key: its Perl (mruby_pl's own tests check it
    # against perl) and the Ruby's own output.
    require File.expand_path("../lib/ppism/ruby_to_perl", PPISM_DIR)

    fixtures = Dir.glob(File.join(PPISM_DIR, "..", "test", "r2p", "fixtures", "*.rb")).sort
    abort "no fixtures under #{PPISM_DIR}/../test/r2p/fixtures" if fixtures.empty?
    failures = []
    fixtures.each do |rb|
      src = File.read(rb)
      expected = capture_stdout { Ppism::RubyToPerl.demo(src) }
      got = run.call(PpismSource.wrap_r2p(src))
      ok = got == expected
      failures << File.basename(rb) unless ok
      puts "#{ok ? "PASS" : "FAIL"} #{File.basename(rb)}"
      puts "  expected: #{expected[0, 200].inspect}\n  got:      #{got[0, 200].inspect}" unless ok
    end

    # What a tree costs under estalloc (PICORB_ALLOC_ESTALLOC, as on iOS):
    # the heap in use with the largest demo's tree held, against without.
    largest = fixtures.max_by { |f| File.size(f) }
    probe = PpismSource.heredoc(File.read(largest), "R2P_RUBY") { |t| "src = <<'#{t}'" } + <<~'RUBY'
      GC.start
      before = PicoRubyVM.memory_statistics[:used]
      tree = Prism.parse(src)
      GC.start
      held = PicoRubyVM.memory_statistics[:used] - before
      perl = Ppism::RubyToPerl.convert(src)
      puts "tree: #{held} bytes held, #{src.bytesize}B of Ruby -> #{perl.bytesize}B of Perl"
    RUBY
    puts "#{File.basename(largest)} #{run.call(probe).strip}"

    abort "smoke:r2p: #{failures.size} failed: #{failures.join(", ")}" unless failures.empty?
    puts "smoke:r2p: ALL OK"
  end
end

namespace :ios do
  namespace :repl do
    desc "Observe the REPL app launched in Perl mode (--perl), once per parser (env: OBSERVE_N, SIM_UDID)"
    task :observe_perl do
      app = built_app(File.join(ROOT, "build", "ios-repl-app"), "*-iphonesimulator",
                      "PicoRubyRunner", "ios:repl:build")
      %w[descent racc lrama].each do |parser|
        observe("repl-perl-#{parser}", app, "com.bash0c7.picoruby.PicoRubyRunner",
                golden: "There's more than 1 way to do it",
                launch_args: ["--perl", "--parser=#{parser}"])
      end
    end

    desc "Observe the REPL app launched in Ruby→Perl mode (--r2p): the seed's Ruby converts, and its Perl round-trips through ppism (env: OBSERVE_N, SIM_UDID)"
    task :observe_r2p do
      app = built_app(File.join(ROOT, "build", "ios-repl-app"), "*-iphonesimulator",
                      "PicoRubyRunner", "ios:repl:build")
      # Printed only when the Perl, run back through ppism, prints what the
      # Ruby printed (Ppism::RubyToPerl.demo).
      observe("repl-r2p", app, "com.bash0c7.picoruby.PicoRubyRunner",
              golden: "round trip (Perl -> ppism -> Ruby): OK", launch_args: ["--r2p"])
    end

    desc "Observe the REPL app launched in Perl AOT mode (--aot): interpreter vs ppism+spinel must agree (env: OBSERVE_N, SIM_UDID)"
    task :observe_aot do
      app = built_app(File.join(ROOT, "build", "ios-repl-app"), "*-iphonesimulator",
                      "PicoRubyRunner", "ios:repl:build")
      observe("repl-aot", app, "com.bash0c7.picoruby.PicoRubyRunner",
              golden: "parity: OK", launch_args: ["--aot"])
    end
  end
end

namespace :smoke do
  desc "Run mruby_pl's coverage probes through repl_eval on every parser and fail where picoruby's output (stdout and stderr, as the REPL shows them) differs from perl's (env: PARSERS)"
  task ppism_probes: :setup do
    run = repl_eval_runner(SMOKE_PPISM_CONFIG, "/tmp/picoruby_repl_eval_ppism", "/tmp/picoruby_ppism_probe.rb")
    require File.expand_path("../test/coverage/coverage", PPISM_DIR)
    probes = Coverage.load_probes
    # The REPL shows stdout and stderr together in the order they were written,
    # so perl's answer is both streams with stdout unbuffered, as on a terminal.
    # The program goes in on stdin so perl names it "-" in its messages as ppism
    # does; the BEGIN shares the first line, so line numbers stay.
    answers = probes.to_h do |probe|
      [probe, probe.expect || IO.popen(["perl", "-"], "r+", err: [:child, :out]) do |io|
        io.write("BEGIN { $| = 1 } #{probe.code}")
        io.close_write
        io.read
      end]
    end
    failed = 0
    (ENV["PARSERS"] || "descent racc lrama").split.each do |parser|
      pass = 0
      fails = []
      probes.each do |probe|
        expected = answers[probe]
        got = run.call("Ppism.run(<<'PPISM_PERL_', parser: :#{parser})\n#{probe.code}PPISM_PERL_\n", null_stdin: true)
        if got == expected
          pass += 1
        else
          fails << "#{probe.area}/#{probe.name}"
        end
      end
      puts fails.map { |f| "FAIL [#{parser}] #{f}" }
      puts "smoke:ppism_probes: #{pass} / #{probes.size} match perl on picoruby (#{parser})"
      failed += fails.size
    end
    abort "smoke:ppism_probes: #{failed} failed" unless failed.zero?
    puts "smoke:ppism_probes: ALL OK"
  end
end

namespace :smoke do
  desc "Run the REPL's Perl AOT comparison (interpreter vs ppism+spinel) through repl_eval on a host build, against perl's output"
  task ppism_aot: [:setup, File.join(ROOT, "examples", "ios", "repl", "picoruby-fib_pl", "mrbgem.rake")] do
    cfg = File.join(ROOT, "build_config", "r2p2-picoruby-host-ppism-aot.rb")
    run = repl_eval_runner(cfg, "/tmp/picoruby_repl_eval_ppism_aot", "/tmp/picoruby_ppism_aot_case.rb")

    require_relative "aot_source"
    pl = File.join(ROOT, "examples", "ios", "repl", "aot-kernel", "fib.pl")
    expected = `perl #{pl.shellescape}`
    failures = []
    %i[descent racc lrama].each do |parser|
      got = run.call(AotSource.compare("FibPl", parser))
      puts got
      aot = got[/== ppism \+ spinel \(AOT, native\) ==\n(.*?)time: /m, 1]
      failures << "#{parser}: AOT output #{aot.inspect} != perl #{expected.inspect}" unless aot == expected
      failures << "#{parser}: no parity: OK" unless got.include?("parity: OK\n")
    end
    abort "smoke:ppism_aot: #{failures.join("; ")}" unless failures.empty?
    puts "smoke:ppism_aot: ALL OK"
  end
end
