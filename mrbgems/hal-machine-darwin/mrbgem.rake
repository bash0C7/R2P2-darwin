MRuby::Gem::Specification.new('hal-machine-darwin') do |spec|
  spec.license = 'MIT'
  spec.author  = 'bash0C7'
  spec.summary = 'picoruby-machine port for iOS and watchOS'

  spec.add_dependency 'picoruby-machine'

  spec.cc.include_paths << "#{MRUBY_ROOT}/mrbgems"
  spec.cc.flags << "-include" << "#{dir}/src/gethostuuid.h"

  posix = "#{MRUBY_ROOT}/mrbgems/picoruby-machine/ports/posix"
  Dir.glob("#{posix}/*.c").reject { |src| File.basename(src) == "hal.c" }.each do |src|
    obj = objfile("#{build_dir}/posix/#{File.basename(src, '.c')}")
    spec.objs << obj
    file obj => src do |t|
      spec.cc.run t.name, t.prerequisites.first
    end
  end

  def spec.setup_compilers
    super
    replaced = "#{build.gems['picoruby-machine'].build_dir}/ports/posix/"
    build.libmruby_objs.reject! { |o| o.is_a?(String) && o.start_with?(replaced) }
  end
end
