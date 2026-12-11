require "minitest/autorun"
require "stringio"
require_relative "aot_source"

# The Ruby the REPL sends in Perl AOT mode runs the compiled-in Perl twice,
# through the interpreter and as the native AOT build, and reports whether
# the two printed the same thing and how long each took.
class TestAotSource < Minitest::Test
  def run_compare(interp_out:, aot_out:, parser: :lrama)
    seen = {}
    ppism = Module.new
    ppism.define_singleton_method(:capture) do |src, parser:|
      seen[:capture] = [src, parser]
      interp_out
    end
    kernel = Module.new
    kernel.define_singleton_method(:run) { aot_out }
    kernel.define_singleton_method(:source) { "print 1;\n" }
    host = Object.new
    host.instance_variable_set(:@ppism, ppism)
    host.instance_variable_set(:@kernel, kernel)
    code = AotSource.compare("@kernel", parser).gsub("Ppism.capture", "@ppism.capture")
    out = StringIO.new
    $stdout = out
    host.instance_eval(code)
    [out.string, seen]
  ensure
    $stdout = STDOUT
  end

  def test_runs_the_compiled_in_perl_through_the_chosen_parser
    _, seen = run_compare(interp_out: "1", aot_out: "1", parser: :racc)
    assert_equal ["print 1;\n", :racc], seen[:capture]
  end

  def test_shows_both_outputs_and_parity_ok_when_they_agree
    out, = run_compare(interp_out: "2178309\n", aot_out: "2178309\n")
    assert_match(/== ppism \(interpreter, lrama\) ==\n2178309\ntime: [\d.]+s\n/, out)
    assert_match(/== ppism \+ spinel \(AOT, native\) ==\n2178309\ntime: [\d.]+s\n/, out)
    assert_includes out, "parity: OK\n"
  end

  def test_reports_a_mismatch
    out, = run_compare(interp_out: "1\n", aot_out: "2\n")
    assert_includes out, "parity: MISMATCH\n"
    refute_includes out, "parity: OK"
  end
end

# The REPL app builds the same Ruby in Swift (AotSource.swift).
class TestAotSourceSwift < Minitest::Test
  SWIFT = File.expand_path("../examples/ios/repl/Sources/AotSource.swift", __dir__)

  def test_swift_builder_matches_ruby_builder
    require "tmpdir"
    Dir.mktmpdir do |dir|
      main = File.join(dir, "main.swift")
      File.write(main, %(print(AotSource.compare(name: "FibPl", parser: "descent"), terminator: "")\n))
      exe = File.join(dir, "cmp")
      assert system("xcrun", "swiftc", "-o", exe, SWIFT, main), "swiftc failed"
      assert_equal AotSource.compare("FibPl", :descent), IO.popen([exe], &:read)
    end
  end
end
