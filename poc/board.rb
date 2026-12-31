# A small board of messages that stations pass on to each other:
#   board.rb DIR NAME post TEXT
#   board.rb DIR NAME list
#   board.rb DIR NAME read ID
#   board.rb DIR NAME sync tcp:PORT|listen:PORT|tty:PATH [flip=N] [lose=N]
# DIR holds the posts that the station NAME has, a file for each. sync gives the other side the posts
# that it lacks and takes those that this side lacks, whoever wrote them, so that a post reaches
# stations that its writer never meets. Frames are those of HDLC, 8 bits in a byte of the line.
#
# Nothing here proves who wrote a post, and everyone can read all. It is not for amateur radio: that
# would need a call sign in each transmission, as AX.25 has it.
load "#{File.dirname(__FILE__)}/line.rb"

# The posts in a directory. An id is the name of the writer, a - and a number from 1 on.
class Board
  # The most bytes of a post, so that it fits in a frame.
  MOST = 200

  def self.name?(name)
    name.bytesize > 0 && name.bytesize <= 8 && name.bytes.all? { |byte| (byte >= 97 && byte <= 122) || (byte >= 48 && byte <= 57) }
  end

  def initialize(dir)
    @dir = dir
    # the number of posts of each writer, which are here from 1 on without a gap
    @counts = {}
    Dir.entries(dir).each do |file|
      name, number = file.split("-")
      @counts[name] = [@counts[name] || 0, number.to_i].max if number && Board.name?(name)
    end
  end

  attr_reader :counts

  # Keeps +text+ as the post +number+ of +name+, if it is the next one, and returns whether it is.
  def keep(name, number, text)
    return false if !Board.name?(name) || number != (@counts[name] || 0) + 1 || text.bytesize < 1 || text.bytesize > MOST

    File.open("#{@dir}/#{name}-#{number}", "wb") { |file| file.write(text) }
    @counts[name] = number
    true
  end

  def ids = @counts.keys.sort.map { |name| (1..@counts[name]).to_a.map { |number| "#{name}-#{number}" } }.flatten

  # The text of the post +id+, or nil.
  def read(id)
    ids.include?(id) ? File.open("#{@dir}/#{id}", "rb") { |file| file.read } : nil
  end

  # The ids that are here and not where there are +counts+.
  def beyond(counts)
    ids.select do |id|
      name, number = id.split("-")
      number.to_i > (counts[name] || 0)
    end
  end
end

# The talk of two boards. Each says how many posts of each writer it has: H and name=number, with a
# space between two. The other one answers with the posts that go beyond, P, id, a space and the text.
# What is lost on the way is still missing the next time.
class Exchange
  attr_reader :given, :taken

  def initialize(board)
    @board = board
    @encoder = HDLC::Encoder.new
    @decoder = HDLC::Decoder.new
    @given = []
    @taken = []
    @same = false
  end

  # What this side has, as bytes of the line.
  def hello = frame("H" + @board.counts.map { |name, count| "#{name}=#{count}" }.join(" "))

  # Takes the next +bytes+ of the line and returns those to send.
  def hear(bytes)
    out = ""
    @decoder.decode(unpacked(bytes)).each do |message|
      case message.byteslice(0, 1)
      when "H" then out << answer(counts_of(message.byteslice(1, message.bytesize)))
      when "P" then post(message.byteslice(1, message.bytesize))
      end
    end
    out
  end

  # Whether the other side had the same posts when it last said so.
  def same? = @same

  private

  def answer(counts)
    more = @board.beyond(counts)
    # a few at a time, for the other side says soon what it has then
    more = more[0, 5]
    more.each { |id| @given << id unless @given.include?(id) }
    @same = more.empty? && counts.all? { |name, count| (@board.counts[name] || 0) >= count }
    more.map { |id| frame("P#{id} #{@board.read(id)}") }.join
  end

  def counts_of(text)
    counts = {}
    text.split(" ").each do |pair|
      name, count = pair.split("=")
      counts[name] = count.to_i if count && Board.name?(name)
    end
    counts
  end

  def post(text)
    space = text.index(" ")
    return unless space

    id = text.byteslice(0, space)
    name, number = id.split("-")
    @taken << id if number && @board.keep(name, number.to_i, text.byteslice(space + 1, text.bytesize))
  end

  # The bits of a frame, 8 in a byte. The 1s that fill the last one are no frame.
  def frame(message)
    bits = @encoder.encode(message)
    bits << "\1" while bits.bytesize % 8 != 0
    out = "\0" * (bits.bytesize / 8)
    bits.bytesize.times { |i| out.setbyte(i / 8, out.getbyte(i / 8) | (bits.getbyte(i) << (i % 8))) }
    out
  end

  def unpacked(bytes)
    out = "\0" * (bytes.bytesize * 8)
    out.bytesize.times { |i| out.setbyte(i, (bytes.getbyte(i / 8) >> (i % 8)) & 1) }
    out
  end
end

# Lets the board and the one at the other end of +line+ talk until both have the same. Returns whether
# they do.
def exchange(line, board)
  talk = Exchange.new(board)
  line.write(talk.hello)
  quiet = 0
  goodbyes = 0
  turns = 0
  while turns < 2000
    turns += 1
    came = line.read(0.02)
    break if came.nil?

    quiet = came == "" ? quiet + 1 : 0
    answer = talk.hear(came)
    line.write(answer) if answer != ""
    next if quiet < 5

    # it is quiet: say again what is here, and after both had the same a few times more, as the other
    # side has to hear it too
    quiet = 0
    line.write(talk.hello)
    goodbyes += 1 if talk.same?
    break if goodbyes == 5
  end
  puts "given #{talk.given.size}: #{talk.given.join(' ')}", "taken #{talk.taken.size}: #{talk.taken.join(' ')}"
  talk.same?
end

def first_line(text) = text.split("\n")[0]

dir, name, command, argument, *settings = ARGV
raise "a name has 1 to 8 letters a to z and digits" unless Board.name?(name || "")

board = Board.new(dir)
case command
when "post"
  number = (board.counts[name] || 0) + 1
  raise "a post has 1 to #{Board::MOST} bytes" unless board.keep(name, number, argument || "")

  puts "#{name}-#{number}"
when "list"
  board.ids.each { |id| puts "#{id}  #{first_line(board.read(id))}" }
when "read"
  text = board.read(argument || "")
  puts text || "no post #{argument}"
  exit 1 unless text
when "sync"
  errors = {}
  settings.each do |setting|
    key, value = setting.split("=")
    errors[key.to_sym] = value.to_i
  end
  line = open_line(argument, **errors)
  same = exchange(line, board)
  line.close
  exit(same ? 0 : 1)
else
  raise "post, list, read or sync"
end
