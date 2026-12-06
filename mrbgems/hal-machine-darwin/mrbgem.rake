MRuby::Gem::Specification.new('hal-machine-darwin') do |spec|
  spec.license = 'MIT'
  spec.author  = 'bash0C7'
  spec.summary = 'picoruby-machine port for iOS and watchOS'

  spec.add_dependency 'picoruby-machine'

  spec.cc.include_paths << "#{MRUBY_ROOT}/mrbgems"
  spec.cc.flags << "-include" << "#{dir}/src/gethostuuid.h"

  posix = "#{MRUBY_ROOT}/mrbgems/picoruby-machine/ports/posix"
  spec.cc.define_rules("#{build_dir}/posix", posix)
  Dir.glob("#{posix}/*.c").reject { |src| File.basename(src) == "hal.c" }.each do |src|
    spec.objs << objfile("#{build_dir}/posix/#{File.basename(src, '.c')}")
  end

  def spec.setup_compilers
    super
    replaced = "#{build.gems['picoruby-machine'].build_dir}/ports/posix/"
    removed = build.libmruby_objs.reject! { |o| o.is_a?(String) && o.start_with?(replaced) }
    raise "#{name}: nothing under #{replaced} to remove; picoruby's POSIX hook changed, recheck this override" if build.posix? && removed.nil?
  end
end
