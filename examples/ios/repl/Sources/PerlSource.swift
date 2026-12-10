import Foundation

// Builds the Ruby program that runs a Perl program through picoruby-ppism:
// the Perl goes in a quoted heredoc, so nothing in it is interpolated or
// unescaped; only the terminator line must not occur in it. Mirrors
// rakelib/ppism_source.rb, which rakelib/test_ppism_source.rb checks it
// against.
enum PerlSource {
    static let parsers = ["descent", "racc", "lrama"]

    static func wrap(_ perl: String, parser: String) -> String {
        var src = perl
        if !src.hasSuffix("\n") { src += "\n" }
        let lines = Set(src.split(separator: "\n", omittingEmptySubsequences: false).map(String.init))
        var term = "PPISM_PERL"
        while lines.contains(term) { term += "_" }
        return "Ppism.demo(<<'\(term)', :\(parser))\n\(src)\(term)\n"
    }

    // The iOS keyboard types curly quotes by default, which neither Perl nor
    // Ruby reads as quotes. (UITextView.appearance() cannot turn them off:
    // UIKit asserts on smartQuotesType there.)
    static func straightenQuotes(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{201C}", with: "\"")
            .replacingOccurrences(of: "\u{201D}", with: "\"")
            .replacingOccurrences(of: "\u{2018}", with: "'")
            .replacingOccurrences(of: "\u{2019}", with: "'")
    }
}
