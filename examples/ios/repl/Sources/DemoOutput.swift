import Foundation

// One run's text, split the way Ppism.demo prints it: the program's output
// under "# Output", then the Ruby it became under "# Ruby (<parser>)".
// A Ruby run has neither marker, so all of it is output; so does a Rakefile
// run (PicorakeRepl), which fails when picorake prints "picorake aborted!".
struct DemoOutput: Equatable {
    var output: String
    var ruby: String?
    var parser: String?
    var isError: Bool

    private static let outputMarker = "# Output\n"
    private static let rubyMarker = "# Ruby ("
    private static let rakePrompt = "$ picorake"
    private static let rakeAborted = "picorake aborted!\n"

    static func parse(_ raw: String) -> DemoOutput {
        if raw.hasPrefix("parse error:") {
            return DemoOutput(output: raw, ruby: nil, parser: nil, isError: true)
        }
        guard raw.hasPrefix(outputMarker) else {
            let aborted = raw.hasPrefix(rakePrompt) && raw.contains(rakeAborted)
            return DemoOutput(output: raw, ruby: nil, parser: nil, isError: aborted)
        }
        let body = raw.dropFirst(outputMarker.count)
        // The last marker, not the first: the program may print a line that
        // looks like one, while the emitted Ruby keeps newlines inside its
        // string literals escaped, so none of its lines starts with "#".
        var start: Substring.Index?
        if body.hasPrefix(rubyMarker) { start = body.startIndex }
        if let r = body.range(of: "\n" + rubyMarker, options: .backwards) {
            start = body.index(after: r.lowerBound)
        }
        guard let at = start, let close = body[at...].range(of: ")\n") else {
            return DemoOutput(output: String(body), ruby: nil, parser: nil, isError: false)
        }
        let parser = body[body.index(at, offsetBy: rubyMarker.count)..<close.lowerBound]
        return DemoOutput(output: String(body[..<at]), ruby: String(body[close.upperBound...]),
                          parser: String(parser), isError: false)
    }
}
