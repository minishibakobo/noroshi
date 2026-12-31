# The lines that files.rb and board.rb speak over. On a board a UART goes in the place of Line.

# A line that gives what has come, "" if nothing has, and nil at its end.
class Line
  # Of 10000 bytes that come in +flip+ are wrong and +lose+ are missing.
  def initialize(io, flip: 0, lose: 0)
    @io = io
    @flip = flip
    @lose = lose
    @random = 1
  end

  def write(bytes)
    @io.write(bytes)
    @io.flush
  rescue SystemCallError, IOError
    # the next read tells that the line has ended
    nil
  end

  # Waits up to +seconds+.
  def read(seconds = 0.02)
    return "" unless @io.wait_readable(seconds)

    bytes = @io.read_nonblock(2048, exception: false)
    bytes.is_a?(String) ? hurt(bytes) : nil
  rescue EOFError, SystemCallError, IOError
    nil
  end

  def close
    @io.close
  end

  private

  # +bytes+ with the errors that were asked for.
  def hurt(bytes)
    return bytes if @flip == 0 && @lose == 0

    out = ""
    bytes.bytesize.times do |i|
      byte = bytes.byteslice(i, 1)
      byte.setbyte(0, byte.getbyte(0) ^ (1 << @random % 8)) if chance < @flip
      out << byte unless chance < @lose
    end
    out
  end

  def chance
    @random = (@random * 1103 + 12_345) % 1_048_573
    @random % 10_000
  end
end

# Opens the line that +where+ names: tcp:PORT, listen:PORT or tty:PATH.
def open_line(where, **errors)
  kind, address = where.split(":")
  case kind
  when "tcp"
    tries = 0
    begin
      Line.new(TCPSocket.new("127.0.0.1", address.to_i), **errors)
    rescue SocketError, SystemCallError
      # the other end may not listen yet
      tries += 1
      raise if tries > 250

      sleep 0.02
      retry
    end
  when "listen" then Line.new(TCPServer.new("127.0.0.1", address.to_i).accept, **errors)
  when "tty" then Line.new(File.open(address, "r+b"), **errors)
  else raise "no such line: #{where}"
  end
end
