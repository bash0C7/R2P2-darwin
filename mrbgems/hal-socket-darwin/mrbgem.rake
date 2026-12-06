MRuby::Gem::Specification.new('hal-socket-darwin') do |spec|
  spec.license = 'MIT'
  spec.author  = 'bash0C7'
  spec.summary = 'picoruby-socket port for Apple platforms: SO_NOSIGPIPE, and TLS by mbedTLS on iOS'

  spec.add_dependency 'picoruby-socket'

  spec.cc.flags << "-include" << "#{dir}/src/nosigpipe.h"

  posix = "#{MRUBY_ROOT}/mrbgems/picoruby-socket/ports/posix"
  spec.cc.define_rules("#{build_dir}/posix", posix)
  srcs = Dir.glob("#{posix}/*.c")
  if build.kind_of?(MRuby::CrossBuild)
    spec.add_dependency 'picoruby-mbedtls'
    mbedtls = "#{MRUBY_ROOT}/mrbgems/picoruby-mbedtls"
    spec.cc.include_paths << "#{mbedtls}/lib/mbedtls/include"
    spec.cc.defines << "MBEDTLS_CONFIG_FILE='\"#{mbedtls}/include/mbedtls_config.h\"'"
    spec.cc.flags << '-Wno-undef'
    srcs = srcs.reject { |src| File.basename(src) == "ssl_socket.c" }
    spec.objs << objfile("#{build_dir}/tls/ssl_socket")
  end
  srcs.each { |src| spec.objs << objfile("#{build_dir}/posix/#{File.basename(src, '.c')}") }

  def spec.setup_compilers
    super
    replaced = "#{build.gems['picoruby-socket'].build_dir}/ports/posix/"
    removed = build.libmruby_objs.reject! { |o| o.is_a?(String) && o.start_with?(replaced) }
    raise "#{name}: nothing under #{replaced} to remove; picoruby's POSIX hook changed, recheck this override" if build.posix? && removed.nil?
  end
end
