require "socket"
require "open3"
require "tempfile"

picoruby = ARGV.fetch(0)

server = TCPServer.new("127.0.0.1", 0)
Thread.new { loop { server.accept.close } }

script = Tempfile.new(["nosigpipe", ".rb"])
script.write(<<~RUBY)
  require "socket"
  s = TCPSocket.new("127.0.0.1", #{server.addr[1]})
  20.times do |i|
    begin
      s.write("x" * 4096)
    rescue => e
      puts "write \#{i}: \#{e.class}: \#{e.message}"
      break
    end
    sleep_ms 50
  end
  puts "survived"
RUBY
script.close

out, status = Open3.capture2e(picoruby, script.path)
puts out

if status.signaled?
  puts "FAIL killed by SIG#{Signal.signame(status.termsig)}"
  exit 1
elsif !status.success? || !out.include?("survived")
  puts "FAIL #{status.inspect}"
  exit 1
end
puts "PASS writing to a peer-closed TCP socket raises instead of killing the process"
