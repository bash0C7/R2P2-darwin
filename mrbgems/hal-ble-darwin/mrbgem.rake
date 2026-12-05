MRuby::Gem::Specification.new('hal-ble-darwin') do |spec|
  spec.license = 'MIT'
  spec.author  = 'bash0C7'
  spec.summary = 'picoruby-ble port for Apple platforms: CoreBluetooth'

  spec.add_dependency 'picoruby-ble'
  spec.add_dependency 'picoruby-machine'

  spec.cc.include_paths << "#{MRUBY_ROOT}/mrbgems"

  ext_dir = "#{dir}/ext"
  header  = "#{ext_dir}/PicoBLEDarwin-Swift.h"
  system("swift", "build", "-c", "release", "--package-path", ext_dir,
         "--product", "PicoBLEDarwin",
         "-Xswiftc", "-emit-clang-header-path", "-Xswiftc", header) or
    raise "swift build (PicoBLEDarwin) failed"
  generated = Dir.glob("#{ext_dir}/.build/out/**/GeneratedModuleMaps/PicoBLEDarwin-Swift.h").first
  FileUtils.cp(generated, header) if generated
  File.exist?(header) or raise "swift build (PicoBLEDarwin) produced no PicoBLEDarwin-Swift.h"
  spec.cc.include_paths << ext_dir

  lib_dir = "#{ext_dir}/.build/release"
  build.linker.flags     << "-L#{lib_dir}"
  build.linker.libraries << "PicoBLEDarwin"
  build.linker.flags     << "-Wl,-rpath,#{lib_dir}"
end
