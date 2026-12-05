MRuby::Gem::Specification.new('hal-socket-darwin') do |spec|
  spec.license = 'MIT'
  spec.author  = 'bash0C7'
  spec.summary = 'picoruby-socket port for Apple platforms: SO_NOSIGPIPE, and TLS by mbedTLS on iOS'

  spec.add_dependency 'picoruby-socket'

  spec.cc.flags << "-include" << "#{dir}/src/nosigpipe.h"

  srcs = Dir.glob("#{MRUBY_ROOT}/mrbgems/picoruby-socket/ports/posix/*.c")
  if build.kind_of?(MRuby::CrossBuild)
    spec.add_dependency 'picoruby-mbedtls'
    mbedtls = "#{MRUBY_ROOT}/mrbgems/picoruby-mbedtls"
    spec.cc.include_paths << "#{mbedtls}/lib/mbedtls/include"
    spec.cc.defines << "MBEDTLS_CONFIG_FILE='\"#{mbedtls}/include/mbedtls_config.h\"'"
    spec.cc.flags << '-Wno-undef'
    srcs = srcs.reject { |src| File.basename(src) == "ssl_socket.c" } + ["#{dir}/tls/ssl_socket.c"]
  end

  srcs.each do |src|
    obj = objfile("#{build_dir}/#{File.basename(File.dirname(src))}/#{File.basename(src, '.c')}")
    spec.objs << obj
    file obj => src do |t|
      spec.cc.run t.name, t.prerequisites.first
    end
  end

  def spec.setup_compilers
    super
    replaced = "#{build.gems['picoruby-socket'].build_dir}/ports/posix/"
    build.libmruby_objs.reject! { |o| o.is_a?(String) && o.start_with?(replaced) }
  end
end
