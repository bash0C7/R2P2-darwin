// What the REPL shows for a run: Ppism.demo prints the program's output
// under "# Output" and the Ruby it became under "# Ruby (<parser>)"; the app
// shows them apart. Compiled with Sources/DemoOutput.swift by
// test_demo_output.rb, so it runs on the host without Xcode or a Simulator.

@main
struct DemoOutputTests {
    static var failures = 0

    static func expect<T: Equatable>(_ label: String, _ actual: T, _ want: T) {
        if actual == want {
            print("PASS \(label)")
        } else {
            failures += 1
            print("FAIL \(label): got \(actual) want \(want)")
        }
    }

    static func main() {
        let perl = DemoOutput.parse("# Output\ncount = 42\nperl: 3\n# Ruby (lrama)\n$b = nil;\nputs 1\n")
        expect("perl output is the program's output only", perl.output, "count = 42\nperl: 3\n")
        expect("perl ruby is the translated code", perl.code, "$b = nil;\nputs 1\n")
        expect("perl parser is named", perl.parser, "lrama")
        expect("perl run is not an error", perl.isError, false)
        expect("perl run's code is Ruby", perl.codeLanguage, "Ruby" as String?)

        let r2p = DemoOutput.parse("# Perl (ruby_to_perl)\nuse strict;\nprint 1;\n# Output\n1\n# Output\n")
        expect("ruby to perl code is the Perl", r2p.code, "use strict;\nprint 1;\n")
        expect("ruby to perl code is named Perl", r2p.codeLanguage, "Perl" as String?)
        expect("ruby to perl names its converter", r2p.parser, "ruby_to_perl" as String?)
        expect("ruby to perl output runs to the end, marker lines and all", r2p.output, "1\n# Output\n")
        expect("ruby to perl run is not an error", r2p.isError, false)

        let notConverted = DemoOutput.parse("not converted: line 1: class is not supported\n")
        expect("what cannot be converted is an error", notConverted.isError, true)
        expect("it keeps its message", notConverted.output, "not converted: line 1: class is not supported\n")

        let ruby = DemoOutput.parse("== parity ==\nparity: ALL OK\n")
        expect("plain Ruby output is kept whole", ruby.output, "== parity ==\nparity: ALL OK\n")
        expect("plain Ruby has no translation", ruby.code, nil as String?)

        let silent = DemoOutput.parse("# Output\n# Ruby (racc)\nputs 1\n")
        expect("a program that prints nothing has empty output", silent.output, "")
        expect("its Ruby is still shown", silent.code, "puts 1\n")

        let echo = DemoOutput.parse("# Output\n# Ruby (fake)\n# Ruby (descent)\nx = 1\n")
        expect("a printed marker line stays in the output", echo.output, "# Ruby (fake)\n")
        expect("the last marker starts the Ruby", echo.parser, "descent")

        let bad = DemoOutput.parse("parse error: unexpected '}' at line 3\n")
        expect("a parse error is an error", bad.isError, true)
        expect("a parse error keeps its message", bad.output, "parse error: unexpected '}' at line 3\n")

        let rake = DemoOutput.parse("$ picorake\nRuby: Hello from mruby\n")
        expect("a Rakefile run is all output", rake.output, "$ picorake\nRuby: Hello from mruby\n")
        expect("a Rakefile run that finishes is not an error", rake.isError, false)

        let aborted = DemoOutput.parse("$ picorake -n\n** Execute (dry run) a\n\n$ picorake shell\npicorake aborted!\nsh cannot run on iOS\n")
        expect("a failed Rakefile run is an error", aborted.isError, true)
        expect("a failed Rakefile run keeps all its output", aborted.output,
               "$ picorake -n\n** Execute (dry run) a\n\n$ picorake shell\npicorake aborted!\nsh cannot run on iOS\n")

        if failures > 0 {
            print("\(failures) failure(s)")
            exit(1)
        }
        print("all passed")
    }
}

import Foundation
