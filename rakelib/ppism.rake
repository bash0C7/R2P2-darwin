require_relative "ppism_source"

SMOKE_PPISM_CONFIG = File.join(ROOT, "build_config", "r2p2-picoruby-host-ppism.rb")
PPISM_DIR = ENV["PPISM_DIR"] || File.expand_path("../mruby_pl/picoruby-ppism", ROOT)

namespace :smoke do
  desc "Run mruby_pl's Perl fixtures through repl_eval on a host build with picoruby-ppism, against perl's output"
  task ppism: :setup do
    host_mruby_build(host_env(SMOKE_PPISM_CONFIG), SMOKE_PPISM_CONFIG)
    cli = "/tmp/picoruby_repl_eval_ppism"
    link_bridge(SMOKE_PPISM_CONFIG, "repl_eval_cli.c", cli)

    failures = []
    check = lambda do |label, ruby, expected|
      path = "/tmp/picoruby_ppism_case.rb"
      File.write(path, ruby)
      got = `#{cli.shellescape} #{path.shellescape}`
      got = got.split("# Output\n", 2)[1] || got if ruby.start_with?("Ppism.demo")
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
