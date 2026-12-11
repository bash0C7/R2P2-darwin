# Builds the Ruby the REPL sends in Perl AOT mode: the Perl compiled into the
# app (<Module>.source) runs through the interpreter (Ppism.capture) and as
# the native AOT build (<Module>.run), and the two outputs and times are
# compared. Mirrored by examples/ios/repl/Sources/AotSource.swift.
module AotSource
  TEMPLATE = <<~'RUBY'
    src = NAME.source
    t = Time.now.to_f
    interp = Ppism.capture(src, parser: :PARSER)
    ti = Time.now.to_f - t
    t = Time.now.to_f
    aot = NAME.run
    ta = Time.now.to_f - t
    puts "== ppism (interpreter, PARSER) =="
    print interp
    puts "time: #{ti.round(3)}s"
    puts "== ppism + spinel (AOT, native) =="
    print aot
    puts "time: #{ta.round(3)}s"
    puts interp == aot ? "parity: OK" : "parity: MISMATCH"
    puts "speedup: #{(ti / ta).round(1)}x" if ta > 0
  RUBY

  def self.compare(name, parser)
    TEMPLATE.gsub("NAME", name).gsub("PARSER", parser.to_s)
  end
end
