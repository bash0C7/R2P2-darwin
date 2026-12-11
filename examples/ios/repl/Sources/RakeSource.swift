import Foundation

// Builds the Ruby program that runs a Rakefile through PicorakeRepl
// (picoruby-picorake_repl): the Rakefile goes in a quoted heredoc, so nothing
// in it is interpolated or unescaped; the work dir and the picorake arguments
// go in single-quoted literals. Mirrors rakelib/picorake_source.rb, which
// rakelib/test_picorake_source.rb checks it against.
enum RakeSource {
    static func wrap(_ rakefile: String, dir: String, args: String) -> String {
        var src = rakefile
        if !src.hasSuffix("\n") { src += "\n" }
        let lines = Set(src.split(separator: "\n", omittingEmptySubsequences: false).map(String.init))
        var term = "PICORAKE_RAKEFILE"
        while lines.contains(term) { term += "_" }
        return "PicorakeRepl.run(<<'\(term)', \(literal(dir)), \(literal(args)))\n\(src)\(term)\n"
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
