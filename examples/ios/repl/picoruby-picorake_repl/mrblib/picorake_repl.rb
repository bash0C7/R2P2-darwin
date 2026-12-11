module Picorake
  module DSL
    private

    # Not picorake-spawn's sh: an iOS app cannot start processes, so a task
    # that shells out fails here instead of pretending its command ran.
    def sh(*argv, **opts)
      raise Picorake::Error, "sh cannot run on iOS: an app cannot start processes (#{argv.join(' ')})"
    end
  end
end

module PicorakeRepl
  # Writes `rakefile` to dir/Rakefile and runs picorake there, printing each
  # command line first. Without -T or -n in `args`, it lists the tasks, shows
  # the run order, then runs them.
  def self.run(rakefile, dir, args)
    argv = args.split(" ")
    runs = argv.include?("-T") || argv.include?("-n") ? [argv] : [["-T"], ["-n"] + argv, argv]
    Dir.mkdir(dir) unless Dir.exist?(dir)
    File.open("#{dir}/Rakefile", "w") { |f| f.write(rakefile) }
    home = Dir.pwd
    Dir.chdir(dir)
    begin
      runs.each_with_index do |a, i|
        puts if i > 0
        puts((["$ picorake"] + a).join(" "))
        $stdout.flush
        Picorake::CLI.run(["-f", "Rakefile"] + a)
        $stdout.flush
      end
    ensure
      Dir.chdir(home)
    end
    nil
  end
end
