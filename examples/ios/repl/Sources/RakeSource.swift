import Foundation

// Builds the Ruby program that runs a Rakefile through PicorakeRepl
// (picoruby-picorake_repl): the Rakefile goes in a quoted heredoc, so nothing
// in it is interpolated or unescaped; the work dir and the picorake arguments
// go in single-quoted literals. Mirrors rakelib/picorake_source.rb, which
// rakelib/test_picorake_source.rb checks it against.
enum RakeSource {
    static func wrap(_ rakefile: String, dir: String, args: String) -> String {
        Heredoc.wrap(rakefile, terminator: "PICORAKE_RAKEFILE") { "PicorakeRepl.run(<<'\($0)', \(literal(dir)), \(literal(args)))" }
    }

    static func literal(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'") + "'"
    }

    // The app's own tmp dir: writable in the sandbox, and kept between Runs
    // so a file task that already ran is up to date the next time.
    static var workDir: String {
        (NSTemporaryDirectory() as NSString).appendingPathComponent("picorake")
    }
}
