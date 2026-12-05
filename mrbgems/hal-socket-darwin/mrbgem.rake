MRuby::Gem::Specification.new('hal-socket-darwin') do |spec|
  spec.license = 'MIT'
  spec.author  = 'bash0C7'
  spec.summary = 'picoruby-socket port for iOS: BSD sockets, TLS by mbedTLS'

  spec.add_dependency 'picoruby-socket'
  spec.add_dependency 'picoruby-mbedtls'

  mbedtls = "#{MRUBY_ROOT}/mrbgems/picoruby-mbedtls"
  spec.cc.include_paths << "#{mbedtls}/lib/mbedtls/include"
  spec.cc.defines << "MBEDTLS_CONFIG_FILE='\"#{mbedtls}/include/mbedtls_config.h\"'"
  spec.cc.flags << '-Wno-undef'
  spec.cc.flags << "-include" << "#{dir}/src/nosigpipe.h"

  posix = "#{MRUBY_ROOT}/mrbgems/picoruby-socket/ports/posix"
  Dir.glob("#{posix}/*.c").reject { |src| File.basename(src) == "ssl_socket.c" }.each do |src|
    obj = objfile("#{build_dir}/posix/#{File.basename(src, '.c')}")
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
