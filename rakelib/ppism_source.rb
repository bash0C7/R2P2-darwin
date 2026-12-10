# Builds the Ruby program the REPL sends to run a Perl program through
# picoruby-ppism. The Perl goes in a quoted heredoc, so nothing in it is
# interpolated or unescaped; only the terminator line must not occur in it.
module PpismSource
  def self.wrap(perl, parser)
    perl += "\n" unless perl.end_with?("\n")
    term = "PPISM_PERL"
    lines = perl.lines.map(&:chomp)
    term += "_" while lines.include?(term)
    "Ppism.demo(<<'#{term}', :#{parser})\n#{perl}#{term}\n"
  end
end
