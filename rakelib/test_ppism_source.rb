require "minitest/autorun"
require_relative "ppism_source"

# The Ruby the REPL app sends for a Perl program must carry the Perl text
# byte for byte, whatever quotes, backslashes or interpolation it contains.
class TestPpismSource < Minitest::Test
  def roundtrip(perl)
    captured = nil
    Object.const_set(:Ppism, Module.new) unless defined?(::Ppism)
    ::Ppism.define_singleton_method(:demo) { |src, parser| captured = [src, parser] }
    eval(PpismSource.wrap(perl, :lrama), binding)
    captured
  end

  def test_wraps_plain_perl_unchanged
    assert_equal ["print 1;\n", :lrama], roundtrip("print 1;\n")
  end

  def test_keeps_interpolation_and_backslashes_literal
    perl = %q(my $x = "a\tb #{1} \\ '"; print "$x\n";) + "\n"
    assert_equal perl, roundtrip(perl)[0]
  end

  def test_picks_a_terminator_the_source_does_not_contain
    perl = "print 1;\nPPISM_PERL\nPPISM_PERL_\n"
    assert_equal perl, roundtrip(perl)[0]
  end

  def test_adds_the_missing_final_newline
    assert_equal "print 1;\n", roundtrip("print 1;")[0]
  end
end

# Ruby -> Perl: the Ruby to convert also travels in a quoted heredoc.
class TestR2PSource < Minitest::Test
  def converted(ruby)
    captured = nil
    Object.const_set(:Ppism, Module.new) unless defined?(::Ppism)
    ::Ppism.const_set(:RubyToPerl, Module.new) unless defined?(::Ppism::RubyToPerl)
    ::Ppism::RubyToPerl.define_singleton_method(:demo) { |src| captured = src }
    eval(PpismSource.wrap_r2p(ruby), binding)
    captured
  end

  def test_carries_ruby_with_interpolation_literally
    ruby = %q(puts "a\tb #{1 + 2}") + "\n"
    assert_equal ruby, converted(ruby)
  end

  def test_picks_a_terminator_the_source_does_not_contain
    ruby = "x = 1\nR2P_RUBY\n"
    assert_equal ruby, converted(ruby)
  end
end

# The REPL app builds the same Ruby in Swift (PerlSource.swift and
# RubyToPerlSource.swift, on Heredoc.swift); both must
# agree on every input, including ones that collide with the terminator.
class TestPerlSourceSwift < Minitest::Test
  SOURCES = File.expand_path("../examples/ios/repl/Sources", __dir__)
  PERL = ["Heredoc.swift", "PerlSource.swift"].map { File.join(SOURCES, _1) }
  R2P = ["Heredoc.swift", "RubyToPerlSource.swift"].map { File.join(SOURCES, _1) }
  CASES = ["print 1;\n", "print 1;", %q(print "a\tb #{1} \\ '";) + "\n",
           "PPISM_PERL\nPPISM_PERL_\nx\n", "", "\n\n"]

  def test_swift_wrapper_matches_ruby_wrapper
    require "tmpdir"
    require "json"
    Dir.mktmpdir do |dir|
      main = File.join(dir, "main.swift")
      cases_json = File.join(dir, "cases.json")
      File.write(cases_json, CASES.to_json)
      File.write(main, <<~SWIFT)
        import Foundation
        let data = FileManager.default.contents(atPath: CommandLine.arguments[1])!
        let cases = try! JSONSerialization.jsonObject(with: data) as! [String]
        let out = cases.map { PerlSource.wrap($0, parser: "racc") }
        FileHandle.standardOutput.write(try! JSONSerialization.data(withJSONObject: out))
      SWIFT
      exe = File.join(dir, "wrap")
      assert system("xcrun", "swiftc", "-o", exe, *PERL, main), "swiftc failed"
      got = JSON.parse(IO.popen([exe, cases_json], &:read))
      assert_equal CASES.map { |c| PpismSource.wrap(c, :racc) }, got
    end
  end

  def test_swift_ruby_to_perl_wrapper_matches_ruby_wrapper
    require "tmpdir"
    require "json"
    Dir.mktmpdir do |dir|
      main = File.join(dir, "main.swift")
      cases_json = File.join(dir, "cases.json")
      File.write(cases_json, (CASES + ["R2P_RUBY\nR2P_RUBY_\n"]).to_json)
      File.write(main, <<~SWIFT)
        import Foundation
        let data = FileManager.default.contents(atPath: CommandLine.arguments[1])!
        let cases = try! JSONSerialization.jsonObject(with: data) as! [String]
        let out = cases.map { RubyToPerlSource.wrap($0) }
        FileHandle.standardOutput.write(try! JSONSerialization.data(withJSONObject: out))
      SWIFT
      exe = File.join(dir, "wrap")
      assert system("xcrun", "swiftc", "-o", exe, *R2P, main), "swiftc failed"
      got = JSON.parse(IO.popen([exe, cases_json], &:read))
      assert_equal (CASES + ["R2P_RUBY\nR2P_RUBY_\n"]).map { |c| PpismSource.wrap_r2p(c) }, got
    end
  end
end

class TestStraightenQuotesSwift < Minitest::Test
  SWIFT = File.join(TestPerlSourceSwift::SOURCES, "TypedText.swift")

  def test_curly_quotes_from_the_ios_keyboard_become_straight
    require "tmpdir"
    Dir.mktmpdir do |dir|
      main = File.join(dir, "main.swift")
      File.write(main, %(print(TypedText.straightenQuotes("print \\u{201C}hi\\u{201D}, \\u{2018}x\\u{2019};"), terminator: "")\n))
      exe = File.join(dir, "sq")
      assert system("xcrun", "swiftc", "-o", exe, SWIFT, main), "swiftc failed"
      assert_equal %(print "hi", 'x';), IO.popen([exe], &:read)
    end
  end
end
