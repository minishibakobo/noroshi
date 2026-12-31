# Sends or receives a file over TCP or a serial line, with ZMODEM or as lines of ish:
#   files.rb send|receive zmodem|ish tcp:PORT|listen:PORT|tty:PATH FILE [KEY=NUMBER]...
# FILE is the file to send, or the directory to receive into. No file that is there is changed: if the
# name is taken, the new one gets a number, as in photo-2.jpg. With ZMODEM a file that broke off waits as
# NAME.SIZE.part, and one of the same name and size goes on from its end. The gems know nothing of the line: the classes and the loops here join the two. On a
# board a UART goes in the place of Line, as it has the same write and a read that does not wait.
#   flip=N   wrong bytes in 10000 of what comes in
#   lose=N   bytes in 10000 that do not come in
#   stop=N   breaks the line off after N bytes of the file have come
#   drop=N   lines of ish out of each 62 that do not come in, and crlf=1 other ends of them
direction, form, where, path, *settings = ARGV
WAY = { flip: 0, lose: 0, stop: 0, drop: 0, crlf: 0 }
settings.each do |setting|
  key, value = setting.split("=")
  WAY[key.to_sym] = value.to_i
end

load "#{File.dirname(__FILE__)}/line.rb"

def now = Machine.board_millis

def send_zmodem(line, path)
  size = File.size(path)
  sender = Zmodem::Sender.new(name: File.basename(path), size: size, timeout: 1000)
  first = nil
  File.open(path, "rb") do |file|
    until sender.finished? || sender.failed?
      if sender.wanted
        first ||= sender.wanted
        file.seek(sender.wanted)
        sender.give(file.read(1024) || "")
      end
      bytes = sender.transmit
      line.write(bytes) if bytes != ""
      # while there is more to send nothing has to come
      came = line.read(sender.wanted ? 0 : 0.02)
      break if came.nil?

      sender.receive(came, now)
    end
  end
  line.write(sender.transmit) if sender.finished?
  puts "sent #{File.basename(path)}, #{size} bytes from #{first || 0}: #{sender.finished? ? 'finished' : 'broken off'}"
  sender.finished?
end

# The path for a new file +name+ in +directory+, with a number if there is one already.
def free_path(directory, name)
  dot = name.rindex(".")
  dot = name.bytesize if dot.nil? || dot == 0
  path = "#{directory}/#{name}"
  number = 1
  while File.exist?(path)
    number += 1
    path = "#{directory}/#{name.byteslice(0, dot)}-#{number}#{name.byteslice(dot, name.bytesize)}"
  end
  path
end

def receive_zmodem(line, directory)
  receiver = Zmodem::Receiver.new(timeout: 1000)
  file = nil
  part = nil
  start = 0
  count = 0
  until receiver.finished? || receiver.failed?
    came = line.read
    break if came.nil?

    receiver.receive(came, now)
    if receiver.offered?
      file.close if file
      # without a size nothing tells whether a part is of this file
      part = receiver.size ? "#{directory}/#{receiver.name}.#{receiver.size}.part" : free_path(directory, "#{receiver.name}.part")
      start = File.exist?(part) ? File.size(part) : 0
      start = 0 if start > (receiver.size || 0)
      file = File.open(part, start > 0 ? "ab" : "wb")
      receiver.accept(start)
    end
    data = receiver.data
    file.write(data) if data != ""
    count += data.bytesize
    if receiver.complete? && file
      file.close
      target = free_path(directory, receiver.name)
      File.rename(part, target)
      puts "received #{File.basename(target)}, #{receiver.position} bytes from #{start}: complete"
      file = nil
    end
    bytes = receiver.transmit
    line.write(bytes) if bytes != ""
    break if WAY[:stop] > 0 && count >= WAY[:stop]
  end
  file.close if file
  puts "received #{receiver.name}, #{receiver.position} bytes from #{start}: broken off" unless receiver.complete?
  receiver.complete?
end

def send_ish(line, path)
  File.open(path, "rb") { |file| line.write(Ish::Encoder.new(name: File.basename(path)).encode(file.read || "")) }
  # ish has no answer: the end is a line of its own
  line.write("--- end ---\n")
  puts "sent #{File.basename(path)} as text"
  true
end

# Yields the lines of +text+ as they arrive through a careless mail program. +count+ has the lines so
# far.
def mistreat(text, count)
  text.split("\n").each do |line|
    count[0] += 1
    # the lines of a block follow a comment and 3 first lines
    in_block = (count[0] - 5) % 62
    next if count[0] > 4 && (0...WAY[:drop]).any? { |i| in_block == 7 + i * 11 }

    yield line + (WAY[:crlf] == 1 ? "\r\n" : "\n")
  end
end

def receive_ish(line, directory)
  decoder = Ish::Decoder.new
  kept = ""
  data = ""
  count = [0]
  ended = false
  until ended
    came = line.read
    break if came.nil?

    kept << came
    whole = kept.rindex("\n")
    next unless whole

    mistreat(kept.byteslice(0, whole + 1), count) do |text|
      ended = true if text.start_with?("--- end")
      data << decoder.decode(text)
    end
    kept = kept.byteslice(whole + 1, kept.bytesize)
  end
  data << decoder.finish
  target = free_path(directory, decoder.name) if decoder.complete?
  File.open(target, "wb") { |file| file.write(data) } if target
  puts "received #{target ? File.basename(target) : decoder.name || 'nothing'}, #{data.bytesize} bytes of #{decoder.size || 0}: #{decoder.complete? ? 'complete' : 'not to be read'}"
  decoder.complete?
end

line = open_line(where, flip: WAY[:flip], lose: WAY[:lose])
done = if direction == "send"
         form == "zmodem" ? send_zmodem(line, path) : send_ish(line, path)
       else
         form == "zmodem" ? receive_zmodem(line, path) : receive_ish(line, path)
       end
line.close
exit(done ? 0 : 1)
