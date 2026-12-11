# Perl AOT programs: examples/ios/<example>/aot-kernel/<base>.pl. mruby_pl's
# tools/aot.rb turns each into <base>_pl.rb (module <Base>Pl with run and
# source) under build/aot/ppism/<example>/, which spinel-mrbgem then makes into
# examples/ios/<example>/picoruby-<base>_pl/, the same way an
# aot-kernel/*.rb becomes a gem.
module AotPerl
  def self.kernels(root, build_dir)
    Dir.glob(File.join(root, "examples", "ios", "*", "aot-kernel", "*.pl")).sort.map do |pl|
      example = File.basename(File.dirname(File.dirname(pl)))
      kernel = "#{File.basename(pl, ".pl")}_pl"
      { example: example, kernel: kernel, pl: pl,
        dir: File.join(build_dir, "aot", "ppism", example),
        gem_dir: File.join(root, "examples", "ios", example, "picoruby-#{kernel}") }
    end
  end

  def self.tool(ppism_dir)
    File.expand_path("../tools/aot.rb", ppism_dir)
  end
end
