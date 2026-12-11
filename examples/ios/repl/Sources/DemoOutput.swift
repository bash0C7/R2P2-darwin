import Foundation

// One run's text, split into what the program printed and the code it was
// translated to.
// - Perl (Ppism.demo): the program's output under "# Output", then the Ruby
//   it became under "# Ruby (<parser>)".
// - Ruby -> Perl (Ppism::RubyToPerl.demo): the Perl under
//   "# Perl (ruby_to_perl)" first, then the Ruby's own output under
//   "# Output" to the end.
// A Ruby run has neither marker, so all of it is output; so does a Rakefile
// run (PicorakeRepl), which fails when picorake prints "picorake aborted!".
struct DemoOutput: Equatable {
    var output: String
    var code: String?
    var codeLanguage: String?
    var parser: String?
    var isError: Bool

    static let empty = DemoOutput(output: "", code: nil, codeLanguage: nil, parser: nil, isError: false)

    private static let outputMarker = "# Output\n"
    private static let rubyMarker = "# Ruby ("
    private static let perlMarker = "# Perl ("
    private static let errorPrefixes = ["parse error:", "not converted:"]
    private static let rakePrompt = "$ picorake"
    private static let rakeAborted = "picorake aborted!\n"

    static func parse(_ raw: String) -> DemoOutput {
        if errorPrefixes.contains(where: { raw.hasPrefix($0) }) {
            return DemoOutput(output: raw, code: nil, codeLanguage: nil, parser: nil, isError: true)
        }
        if raw.hasPrefix(perlMarker) { return parsePerlFirst(raw) }
        guard raw.hasPrefix(outputMarker) else {
            let aborted = raw.hasPrefix(rakePrompt) && raw.contains(rakeAborted)
            return DemoOutput(output: raw, code: nil, codeLanguage: nil, parser: nil, isError: aborted)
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
            return DemoOutput(output: String(body), code: nil, codeLanguage: nil, parser: nil, isError: false)
        }
        let parser = body[body.index(at, offsetBy: rubyMarker.count)..<close.lowerBound]
        return DemoOutput(output: String(body[..<at]), code: String(body[close.upperBound...]),
                          codeLanguage: "Ruby", parser: String(parser), isError: false)
    }

    // The first "# Output" line after the Perl, not the last: the program's
    // output follows it to the end and may print such a line itself, while
    // the Perl ends with a newline and holds no line of its own like it.
    private static func parsePerlFirst(_ raw: String) -> DemoOutput {
        guard let close = raw.range(of: ")\n") else {
            return DemoOutput(output: raw, code: nil, codeLanguage: nil, parser: nil, isError: false)
        }
        let parser = String(raw[raw.index(raw.startIndex, offsetBy: perlMarker.count)..<close.lowerBound])
        let rest = raw[close.upperBound...]
        var codeEnd = rest.endIndex
        var output = Substring("")
        if rest.hasPrefix(outputMarker) {
            codeEnd = rest.startIndex
            output = rest.dropFirst(outputMarker.count)
        } else if let m = rest.range(of: "\n" + outputMarker) {
            codeEnd = rest.index(after: m.lowerBound)
            output = rest[m.upperBound...]
        }
        return DemoOutput(output: String(output), code: String(rest[..<codeEnd]),
                          codeLanguage: "Perl", parser: parser, isError: false)
    }
}
