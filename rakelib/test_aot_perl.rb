require "minitest/autorun"
require "tmpdir"
require "fileutils"
require_relative "aot_perl"

# A Perl program dropped into an example's aot-kernel/ becomes an AOT gem:
# its Ruby goes under build/ (a build product), the gem next to the example's
# other generated gems, and the exported name gets _pl so that `sub fib`
# (the Ruby method fib) does not collide with it.
class TestAotPerl < Minitest::Test
  def test_lists_each_perl_program_with_where_its_outputs_go
    Dir.mktmpdir do |root|
      kdir = File.join(root, "examples", "ios", "repl", "aot-kernel")
      FileUtils.mkdir_p(kdir)
      File.write(File.join(kdir, "fib.pl"), "print 1;\n")
      File.write(File.join(kdir, "bench_tick.rb"), "")
      build = File.join(root, "build")
      assert_equal [{ example: "repl", kernel: "fib_pl", pl: File.join(kdir, "fib.pl"),
                      dir: File.join(build, "aot", "ppism", "repl"),
                      gem_dir: File.join(root, "examples", "ios", "repl", "picoruby-fib_pl") }],
                   AotPerl.kernels(root, build)
    end
  end

  def test_generating_needs_ppism_and_its_aot_tool
    ppism = "/x/mruby_pl/picoruby-ppism"
    assert_equal "/x/mruby_pl/tools/aot.rb", AotPerl.tool(ppism)
  end
end
