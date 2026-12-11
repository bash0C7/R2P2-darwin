# Splitting a Ppism.demo run into output and Ruby (Sources/DemoOutput.swift).
# Compiles the Swift source with its test on the host (`ruby test_demo_output.rb`),
# so it needs only swiftc: no Xcode project, no libmruby, no Simulator.
require "tmpdir"

dir = __dir__
Dir.mktmpdir do |tmp|
  bin = File.join(tmp, "demo_output_tests")
  srcs = [File.join(dir, "Sources", "DemoOutput.swift"), File.join(dir, "test", "DemoOutputTests.swift")]
  system("xcrun", "swiftc", "-parse-as-library", *srcs, "-o", bin) or abort "swiftc failed"
  system(bin) or exit 1
end
