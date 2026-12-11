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
        expect("perl ruby is the translated code", perl.ruby, "$b = nil;\nputs 1\n")
        expect("perl parser is named", perl.parser, "lrama")
        expect("perl run is not an error", perl.isError, false)

        let ruby = DemoOutput.parse("== parity ==\nparity: ALL OK\n")
        expect("plain Ruby output is kept whole", ruby.output, "== parity ==\nparity: ALL OK\n")
        expect("plain Ruby has no translation", ruby.ruby, nil as String?)

        let silent = DemoOutput.parse("# Output\n# Ruby (racc)\nputs 1\n")
        expect("a program that prints nothing has empty output", silent.output, "")
        expect("its Ruby is still shown", silent.ruby, "puts 1\n")

        let echo = DemoOutput.parse("# Output\n# Ruby (fake)\n# Ruby (descent)\nx = 1\n")
        expect("a printed marker line stays in the output", echo.output, "# Ruby (fake)\n")
        expect("the last marker starts the Ruby", echo.parser, "descent")

        let bad = DemoOutput.parse("parse error: unexpected '}' at line 3\n")
        expect("a parse error is an error", bad.isError, true)
        expect("a parse error keeps its message", bad.output, "parse error: unexpected '}' at line 3\n")

        if failures > 0 {
            print("\(failures) failure(s)")
            exit(1)
        }
        print("all passed")
    }
}

import Foundation
