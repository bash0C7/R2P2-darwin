MRuby::Gem::Specification.new('hal-cyw43-darwin') do |spec|
  spec.license = 'MIT'
  spec.author  = 'bash0C7'
  spec.summary = 'picoruby-cyw43 port for Apple platforms, which have no CYW43 chip'

  spec.add_dependency 'picoruby-cyw43'
end
