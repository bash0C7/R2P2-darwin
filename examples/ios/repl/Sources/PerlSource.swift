import Foundation

// Builds the Ruby program that runs a Perl program through picoruby-ppism
// (Ppism.demo with the chosen parser). Mirrors PpismSource.wrap in
// rakelib/ppism_source.rb, which rakelib/test_ppism_source.rb checks it
// against.
enum PerlSource {
    static let parsers = ["descent", "racc", "lrama"]

    static func wrap(_ perl: String, parser: String) -> String {
        Heredoc.wrap(perl, terminator: "PPISM_PERL") { "Ppism.demo(<<'\($0)', :\(parser))" }
    }
}
