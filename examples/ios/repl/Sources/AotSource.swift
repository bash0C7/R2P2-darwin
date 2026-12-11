import Foundation

// Builds the Ruby the REPL sends in Perl AOT mode: the Perl compiled into the
// app (<Module>.source) runs through the interpreter (Ppism.capture) and as
// the native AOT build (<Module>.run), and the two outputs and times are
// compared. Mirrors rakelib/aot_source.rb, which rakelib/test_aot_source.rb
// checks it against.
enum AotSource {
    // The module of the Perl program compiled into the app: examples/ios/repl/aot-kernel/fib.pl.
    static let name = "FibPl"

    static func compare(name: String, parser: String) -> String {
        #"""
        src = \#(name).source
        t = Time.now.to_f
        interp = Ppism.capture(src, parser: :\#(parser))
        ti = Time.now.to_f - t
        t = Time.now.to_f
        aot = \#(name).run
        ta = Time.now.to_f - t
        puts "== ppism (interpreter, \#(parser)) =="
        print interp
        puts "time: #{ti.round(3)}s"
        puts "== ppism + spinel (AOT, native) =="
        print aot
        puts "time: #{ta.round(3)}s"
        puts interp == aot ? "parity: OK" : "parity: MISMATCH"
        puts "speedup: #{(ti / ta).round(1)}x" if ta > 0

        """#
    }

    // Shows the compiled-in Perl in the editor.
    static func source(name: String) -> String {
        "print \(name).source\n"
    }
}
