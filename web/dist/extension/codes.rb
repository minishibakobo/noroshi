# Text to QR codes and back. codes.js has what it calls: the page, and pictures and dots as files in memory.

# What a code holds. Without a number it is the text alone, which any reader can read. With one it is a
# 0, which no text begins with, then the number that picoruby-sequence gives the text, then how many
# pieces of the text are enough, and one piece. A short text is one piece.
module Code
  NUMBER = 4
  HEAD = 1 + NUMBER + 1
  # what picoruby-fragment puts before a piece
  PIECE = 3
end

# Makes the codes for texts.
class CodeSender
  # More are too long to wait for.
  MOST = 200

  def initialize(session)
    @numbers = Sequence::Encoder.new(session: session)
    @session = Sequence::Encoder.new(session: session).encode("").byteslice(0, 2)
    @count = 0
    self.version = 6
  end

  attr_reader :codes
  # How many texts have a number so far.
  attr_reader :count

  def version=(version)
    @codes = QR::Encoder.new(version: version)
    @piece = @codes.capacity - Code::HEAD - Code::PIECE
    @splitter = Fragment::Splitter.new(size: @piece)
  end

  # Whether the code that holds +bytes+ is from here.
  def own?(bytes) = bytes.start_with?("\0" + @session)

  # The dots of the code for +text+ without a number.
  def plain(text) = @codes.encode(text)

  # The dots of each code for +text+, with the next number.
  def encode(text)
    number = @numbers.encode("")
    @count += 1
    # its size goes in front, and 0s after it until all pieces are full
    bytes = (text.bytesize >> 8).chr + (text.bytesize & 255).chr + text
    enough = enough_for(text)
    bytes << "\0" * (enough * @piece - bytes.bytesize)
    # a quarter more, so that whoever misses some need not wait for them to come again
    bytes = ReedSolomon::Encoder.new(data: enough, check: (enough + 3) / 4).encode(bytes) if enough > 1
    @splitter.split(bytes).map { |piece| @codes.encode("\0" + number + enough.chr + piece) }
  end

  # How many pieces +text+ takes.
  def enough_for(text) = (text.bytesize + 2 + @piece - 1) / @piece

  # The most bytes that a text may have.
  def most = [MOST * @piece - 2, 65_535].min
end

# The pieces of one text.
class Pieces
  # How many are there, and how many are enough.
  attr_reader :got, :enough

  def initialize(enough, size)
    @enough = enough
    @size = size
    @joiner = Fragment::Joiner.new
    @got = 0
  end

  # Whether pieces of +size+ bytes, of which +enough+ are enough, can be of this text: all have one size.
  def fit?(enough, size) = enough == @enough && size == @size

  # Takes the next piece, and returns the text if there are enough. A piece that cannot be is passed over.
  def take(piece)
    count = piece.getbyte(2)
    return nil if @enough == 0 || @enough > count || piece.getbyte(1) >= count

    all = @joiner.join(piece)
    @got = count - (all ? 0 : @joiner.missing.size)
    return nil if @got < @enough

    bytes = all || @joiner.incomplete
    if count > @enough
      code = ReedSolomon::Decoder.new(data: @enough, check: count - @enough)
      bytes = code.decode(bytes, all ? [] : @joiner.lost)
    end
    return nil if bytes.nil? || bytes.bytesize < 2

    size = bytes.getbyte(0) * 256 + bytes.getbyte(1)
    size > bytes.bytesize - 2 ? nil : bytes.byteslice(2, size)
  end
end

# Puts the texts together from what the codes hold, and gives each of them once.
class CodeReceiver
  # More texts than these are not put together at the same time.
  MOST = 8

  # The Pieces that the last code belongs to, or nil.
  attr_reader :pieces
  # The number of the last text, from 1, or 0 if it has none.
  attr_reader :number

  def initialize
    @numbers = Sequence::Decoder.new
    @begun = {}
    @text = nil
    @number = 0
  end

  # Takes the bytes of a code and returns the text that is complete with it, or nil. What begins as a
  # code with a number and is none is passed over.
  def take(bytes)
    return plain(bytes) if bytes.getbyte(0) != 0
    return nil if bytes.bytesize <= Code::HEAD + Code::PIECE

    number = bytes.byteslice(1, Code::NUMBER)
    # what is complete comes again and again
    return nil if @numbers.seen?(number)

    enough = bytes.getbyte(Code::HEAD - 1)
    piece = bytes.byteslice(Code::HEAD, bytes.bytesize - Code::HEAD)
    @pieces = @begun[number]
    @pieces = @begun[number] = Pieces.new(enough, piece.bytesize) unless @pieces && @pieces.fit?(enough, piece.bytesize)
    @begun.shift if @begun.size > MOST
    text = @pieces.take(piece)
    return nil unless text

    @begun.delete(number)
    @pieces = nil
    text = @numbers.decode(number + text)
    @number = @numbers.number + 1
    text
  end

  # The numbers that did not come, from 1.
  def missing = @numbers.missing.map { |number| number + 1 }

  private

  # Without a number only the last text is known not to be new.
  def plain(bytes)
    return nil if bytes == "" || bytes == @text

    @number = 0
    @text = bytes
  end
end

class Screen
  def initialize
    @sender = CodeSender.new(PAGE.session)
    @finders = {}
    @decoder = QR::Decoder.new(margin: 0)
    @spent = 0.0
    reset
  end

  def version=(version)
    @sender.version = version
  end

  def reset
    @receiver = CodeReceiver.new
    @arrived = 0
    @seen = 0
    @read = 0
    @failed = 0
    show
  end

  # Shows +text+, or each line of it as a text of its own, with numbers or as it is.
  def send(text, numbers:, lines:)
    texts = lines ? text.split("\n").reject { |line| line == "" } : [text]
    return PAGE.problem("文を入れてください") if texts.empty? || text == ""

    problem = problem_with(texts, numbers)
    return PAGE.problem(problem) if problem

    places = []
    File.open("/codes", "wb") do |file|
      texts.each_with_index do |one, i|
        codes = numbers ? @sender.encode(one) : [@sender.plain(one)]
        name = numbers ? "#{@sender.count}番" : (texts.size > 1 ? "#{i + 1}通目" : "番号なし")
        codes.each_with_index do |dots, n|
          file.write(dots)
          places << (codes.size > 1 ? "#{name}の#{n + 1}/#{codes.size}枚目" : name)
        end
        # the page goes on meanwhile
        sleep 0.001
      end
    end
    PAGE.codes(@sender.codes.side, places.size, places.join("\n"))
  end

  # Looks at the next picture and returns whether there was one.
  def look
    size = PAGE.picture
    return false if size == ""

    finder = @finders[size] ||= begin
      width, height = size.split(" ").map { |places| places.to_i }
      # camera.js has a few sizes, but a window that changes its own would need more and more
      @finders.clear if @finders.size >= 8
      QRImage::Finder.new(width: width, height: height)
    end
    picture = File.open("/picture", "rb") { |file| file.read }
    start = PAGE.now
    found = finder.find(picture)
    texts = found.map { |dots| @decoder.decode(dots) }.compact
    @spent = @spent * 0.9 + (PAGE.now - start) * 0.1
    @seen += 1
    @failed += 1 if texts.empty? && !found.empty?
    # a call shows its own side too, and to read that is no reason to stay at a size that misses the other
    texts = texts.reject { |bytes| @sender.own?(bytes) } unless PAGE.inside
    @read += 1 unless texts.empty?
    PAGE.tried(!texts.empty?)
    texts.each { |bytes| take(bytes) }
    show
    true
  end

  private

  # Why the texts cannot be shown, or nil.
  def problem_with(texts, numbers)
    longest = texts.map { |text| text.bytesize }.max
    most = numbers ? @sender.most : @sender.codes.capacity
    return "文が長すぎます（#{longest}バイト。#{numbers ? '' : '番号なしでは'}#{most}バイトまで）" if longest > most

    count = numbers ? texts.inject(0) { |sum, text| sum + @sender.enough_for(text) } : texts.size
    count > CodeSender::MOST ? "多すぎます（#{count}枚。#{CodeSender::MOST}枚まで）" : nil
  end

  def take(bytes)
    text = @receiver.take(bytes)
    return unless text

    @arrived += 1
    PAGE.code_arrived(@receiver.number, text, text.bytesize)
  end

  def show
    PAGE.code_count(@arrived, @seen, @read, @failed, @spent)
    pieces = @receiver.pieces
    PAGE.pieces(pieces ? pieces.got : 0, pieces ? pieces.enough : 0)
    PAGE.missing(ranges(@receiver.missing))
  end

  # "1、3〜5" for 1, 3, 4 and 5.
  def ranges(numbers)
    parts = []
    numbers.each do |number|
      if parts[-1] && parts[-1][1] == number - 1
        parts[-1][1] = number
      else
        parts << [number, number]
      end
    end
    parts.map { |first, last| first == last ? first.to_s : "#{first}〜#{last}" }.join("、")
  end
end
