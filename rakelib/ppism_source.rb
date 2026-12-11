# Builds the Ruby program the REPL sends to run a Perl program through
# picoruby-ppism. The Perl goes in a quoted heredoc, so nothing in it is
# interpolated or unescaped; only the terminator line must not occur in it.
module PpismSource
  def self.wrap(perl, parser)
    heredoc(perl, "PPISM_PERL") { |term| "Ppism.demo(<<'#{term}', :#{parser})" }
  end

  # Ruby -> Perl (picoruby-ppism-r2p): prints the Perl for the Ruby source.
  def self.wrap_r2p(ruby)
    heredoc(ruby, "R2P_RUBY") { |term| "print Ppism::RubyToPerl.convert(<<'#{term}')" }
  end

  def self.heredoc(text, term)
    text += "\n" unless text.end_with?("\n")
    lines = text.lines.map(&:chomp)
    term += "_" while lines.include?(term)
    "#{yield term}\n#{text}#{term}\n"
  end
end
