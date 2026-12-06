require "torch"

torch = Torch.new
puts "torch: blinking every 0.5s"

loop do
  torch.on
  sleep 0.5
  torch.off
  sleep 0.5
end
