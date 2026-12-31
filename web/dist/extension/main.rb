# Runs what sound.rb and codes.rb have for the page. main.js puts the three together.
sound = PageSound.new
station = Station.new(sound)
screen = Screen.new
PAGE.ready
loop do
  begin
    command = PAGE.command
    if command == ""
      heard = station.listen
      seen = screen.look
      # it always sleeps, also if there are pictures without end: the browser draws and runs nothing else
      # before a task does
      sleep heard || seen ? 0.004 : 0.02
      next
    end

    name, value = command.split(" ", 2)
    value ||= ""
    case name
    when "rate" then station.rate = value.to_i
    when "baud" then station.baud = value.to_i
    when "tones" then station.tones = value.split(" ").map { |tone| tone.to_i }
    when "inside" then sound.inside = value == "1"
    when "say" then station.send(value)
    when "series" then station.series(value.to_i)
    when "forget_sounds" then station.reset
    when "version" then screen.version = value.to_i
    when "show"
      how, text = value.split(" ", 2)
      screen.send(text || "", numbers: how.include?("n"), lines: how.include?("l"))
    when "forget_codes" then screen.reset
    end
  rescue StandardError => e
    # the next command, sound or picture may do
    PAGE.problem("#{e.class}: #{e.message}")
    sleep 0.02
  end
end
