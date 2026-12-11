# Builds the Ruby program the REPL sends to run a Rakefile through
# PicorakeRepl (examples/ios/repl/picoruby-picorake_repl). The Rakefile goes
# in a quoted heredoc, so nothing in it is interpolated or unescaped; the work
# dir and the picorake arguments go in single-quoted literals.
module PicorakeSource
  def self.wrap(rakefile, dir, args)
    rakefile += "\n" unless rakefile.end_with?("\n")
    term = "PICORAKE_RAKEFILE"
    lines = rakefile.lines.map(&:chomp)
    term += "_" while lines.include?(term)
    "PicorakeRepl.run(<<'#{term}', #{literal(dir)}, #{literal(args)})\n#{rakefile}#{term}\n"
  end

  def self.literal(text)
    "'" + text.gsub(/[\\']/) { |c| "\\#{c}" } + "'"
  end
end
