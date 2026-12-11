import Foundation

// Builds the Ruby program that converts a Ruby program to Perl through
// picoruby-ppism-r2p (Ppism::RubyToPerl.demo prints the Perl, then runs the
// Ruby). Mirrors PpismSource.wrap_r2p in rakelib/ppism_source.rb, which
// rakelib/test_ppism_source.rb checks it against.
enum RubyToPerlSource {
    static func wrap(_ ruby: String) -> String {
        Heredoc.wrap(ruby, terminator: "R2P_RUBY") { "Ppism::RubyToPerl.demo(<<'\($0)')" }
    }
}
