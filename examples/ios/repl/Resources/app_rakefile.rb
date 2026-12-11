# picorake on PicoRuby: a Rakefile in your pocket
desc "Ruby, Perl and a file, in dependency order"
task default: [:ruby, :perl, "hello.txt", "talk:greet"]

desc "Say hello in Ruby"
task :ruby do
  puts "Ruby: Hello from #{RUBY_ENGINE}"
end

desc "Say hello in Perl (after Ruby)"
task perl: :ruby do
  Ppism.run('say "Perl: Hello from Perl ", 5 + 37;')
end

desc "Write hello.txt (Run again: it is up to date)"
file "hello.txt" do |t|
  File.open(t.name, "w") { |f| f.puts "made by picorake" }
  puts "File: wrote #{t.name}"
end

namespace :talk do
  desc "Greet a place"
  task :greet, [:place] do |t, args|
    puts "Rake: Hello, #{args[:place] || "Kanagawa.pm"}!"
  end
end

desc "Run uname (iOS cannot start processes)"
task :shell do
  sh "uname", "-a"
end
