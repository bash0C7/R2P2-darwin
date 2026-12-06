MRuby::Gem::Specification.new('hal-console-darwin') do |spec|
  spec.license = 'MIT'
  spec.author  = 'bash0C7'
  spec.summary = 'picoruby-io-console port for iOS and watchOS'

  spec.add_dependency 'picoruby-io-console'

  def spec.setup_compilers
    super
    replaced = "#{build.gems['picoruby-io-console'].build_dir}/ports/posix/"
    removed = build.libmruby_objs.reject! { |o| o.is_a?(String) && o.start_with?(replaced) }
    raise "#{name}: nothing under #{replaced} to remove; picoruby's POSIX hook changed, recheck this override" if build.posix? && removed.nil?
  end
end
