import Foundation

// Builds the Ruby program that runs a Perl program through picoruby-ppism:
// the Perl goes in a quoted heredoc, so nothing in it is interpolated or
// unescaped; only the terminator line must not occur in it. Mirrors
// rakelib/ppism_source.rb, which rakelib/test_ppism_source.rb checks it
// against.
enum PerlSource {
    static let parsers = ["descent", "racc", "lrama"]

    static func wrap(_ perl: String, parser: String) -> String {
        heredoc(perl, terminator: "PPISM_PERL") { "Ppism.demo(<<'\($0)', :\(parser))" }
    }

    // Ruby -> Perl through picoruby-ppism-r2p: prints the Perl, then runs
    // the Ruby. Mirrors PpismSource.wrap_r2p.
    static func wrapRubyToPerl(_ ruby: String) -> String {
        heredoc(ruby, terminator: "R2P_RUBY") { "Ppism::RubyToPerl.demo(<<'\($0)')" }
    }

    private static func heredoc(_ text: String, terminator: String, call: (String) -> String) -> String {
        var src = text
        if !src.hasSuffix("\n") { src += "\n" }
        let lines = Set(src.split(separator: "\n", omittingEmptySubsequences: false).map(String.init))
        var term = terminator
        while lines.contains(term) { term += "_" }
        return "\(call(term))\n\(src)\(term)\n"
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
