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
