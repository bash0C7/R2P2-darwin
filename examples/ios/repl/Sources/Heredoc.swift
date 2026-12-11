import Foundation

// A text as a quoted heredoc of a Ruby call: nothing in it is interpolated or
// unescaped, so only the terminator line must not occur in it, and the
// terminator grows a _ until it does not. `call` writes the line that opens
// the heredoc, given the terminator.
enum Heredoc {
    static func wrap(_ text: String, terminator: String, call: (String) -> String) -> String {
        var src = text
        if !src.hasSuffix("\n") { src += "\n" }
        let lines = Set(src.split(separator: "\n", omittingEmptySubsequences: false).map(String.init))
        var term = terminator
        while lines.contains(term) { term += "_" }
        return "\(call(term))\n\(src)\(term)\n"
    }
}
