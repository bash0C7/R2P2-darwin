# iOS Simulator (arm64) cross-build for the Virtual Peripheral example: the
# bare picoruby VM/compiler PLUS picoruby-ble built with its Apple/Darwin
# (CoreBluetooth) port. EXAMPLE-SCOPED — BLE lives only in this config so
# every other target's libmruby.a keeps linking without it.
#
# The cc.defines below are the define set shared by
# every cross-build config in this repo; MRB_INT64 / MRB_NO_BOXING in
# particular fix the mrb_value ABI.

sdk_path = `xcrun --sdk iphonesimulator --show-sdk-path`.strip
clang    = `xcrun --sdk iphonesimulator --find clang`.strip
ar       = `xcrun --sdk iphonesimulator --find ar`.strip
ios_min  = ENV["IOS_MIN"] || "17.0"

MRuby::CrossBuild.new("ios-vperiph-sim") do |conf|
  conf.toolchain :clang

  # The gcc/clang toolchain adds -lm by default, but libm is part of libSystem
  # on Apple platforms and the SDK marks it unavailable as a separate library.
  # Remove it to avoid link failure.
  conf.linker.libraries.delete("m")

  conf.cc.command       = clang
  conf.linker.command   = clang
  conf.archiver.command = ar
  conf.cc.host_command  = "clang"   # builds mrbc / compiler for the host

  conf.cc.flags << "-arch" << "arm64"
  conf.cc.flags << "-isysroot" << sdk_path
  conf.cc.flags << "-mios-simulator-version-min=#{ios_min}"

  conf.cc.defines << "MRB_TICK_UNIT=4"
  conf.cc.defines << "MRB_TIMESLICE_TICK_COUNT=3"
  conf.cc.defines << "PICORB_ALLOC_ALIGN=8"
  conf.cc.defines << "PICORB_ALLOC_ESTALLOC"
  conf.cc.defines << "PICORB_PLATFORM_POSIX"   # Darwin IS POSIX (XNU + BSD libc)
  conf.cc.defines << "PICORB_PLATFORM_DARWIN"  # ...and darwin (additive)
  conf.cc.defines << "MRB_INT64"
  conf.cc.defines << "MRB_NO_BOXING"
  conf.cc.defines << "MRB_UTF8_STRING"

  conf.picoruby

  conf.gem core: "mruby-compiler"

  # picoruby-ble's mrblib needs mruby-string-ext at LOAD time, not just at
  # runtime: picoruby-require's load_paths calls String#start_with?, so the
  # unguarded-by-prebuilt require "cyw43" at the top of ble.rb raises
  # NoMethodError (not LoadError) without it, slipping past ble.rb's
  # rescue LoadError and silently skipping the whole BLE Ruby layer at
  # mrb_open (class BLE then exists C-only: no constants, no scan).
  # Array#pack / sprintf are the runtime users.
  mruby_mrbgems = "#{MRUBY_ROOT}/mrbgems/picoruby-mruby/lib/mruby/mrbgems"
  conf.gem gemdir: "#{mruby_mrbgems}/mruby-string-ext"
  conf.gem gemdir: "#{mruby_mrbgems}/mruby-pack"
  conf.gem gemdir: "#{mruby_mrbgems}/mruby-sprintf"

  conf.ports :darwin, :posix
  # picoruby-machine carries the Estalloc heap glue the VM links against
  # (mrb_basic_alloc_func / mrb_open_with_custom_alloc) and the Machine module.
  # Upstream configs get it through gembox "core"; this reduced gem set adds it
  # explicitly.
  conf.gem core: "picoruby-machine"
  conf.gem gemdir: File.expand_path("../mrbgems/hal-machine-darwin", __dir__)
  conf.gem gemdir: File.expand_path("../mrbgems/hal-console-darwin", __dir__)

  # picoruby-ble's picoruby-mbedtls dependency stays: ble.rb does
  # `require 'mbedtls'` at boot and the GATT database hash uses MbedTLS::CMAC,
  # so stripping it leaves the BLE Ruby layer unloaded (BLE.new then fails with
  # "wrong number of arguments").
  conf.gem core: "picoruby-ble"
  conf.gem gemdir: File.expand_path("../mrbgems/hal-ble-darwin", __dir__)
  conf.gem gemdir: File.expand_path("../mrbgems/hal-cyw43-darwin", __dir__)
end
