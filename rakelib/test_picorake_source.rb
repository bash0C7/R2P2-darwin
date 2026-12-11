require "minitest/autorun"
require_relative "picorake_source"

# The Ruby the REPL app sends for a Rakefile must hand PicorakeRepl.run the
# Rakefile, the work dir and the picorake arguments byte for byte.
class TestPicorakeSource < Minitest::Test
  def roundtrip(rakefile, dir = "/tmp/picorake", args = "")
    captured = nil
    Object.const_set(:PicorakeRepl, Module.new) unless defined?(::PicorakeRepl)
    ::PicorakeRepl.define_singleton_method(:run) { |*a| captured = a }
    eval(PicorakeSource.wrap(rakefile, dir, args), binding)
    captured
  end

  def test_passes_rakefile_dir_and_args
    assert_equal ["task :a\n", "/tmp/x", "-n a"], roundtrip("task :a\n", "/tmp/x", "-n a")
  end

  def test_keeps_interpolation_and_backslashes_in_the_rakefile_literal
    rakefile = %q(task(:a) { puts "#{1} \\ '\t" }) + "\n"
    assert_equal rakefile, roundtrip(rakefile)[0]
  end

  def test_quotes_and_backslashes_in_dir_and_args_survive
    assert_equal ["x\n", %q(/tmp/it's\dir), %q(greet[it's,a\b])],
                 roundtrip("x\n", %q(/tmp/it's\dir), %q(greet[it's,a\b]))
  end

  def test_picks_a_terminator_the_rakefile_does_not_contain
    rakefile = "task :a\nPICORAKE_RAKEFILE\nPICORAKE_RAKEFILE_\n"
    assert_equal rakefile, roundtrip(rakefile)[0]
  end

  def test_adds_the_missing_final_newline
    assert_equal "task :a\n", roundtrip("task :a")[0]
  end
end
