# A piece begins with 3 bytes: a number for the message, one for the piece from 0 on, and how many
# pieces there are.
module Fragment
  class Splitter
    # Pieces have +size+ bytes after their numbers, the last one of a message maybe less.
    def initialize(size:)
      raise ArgumentError, "size must be 1 or more" if size < 1

      @size = size
      @message = 0
    end

    # The pieces of +bytes+, up to 255.
    def split(bytes)
      count = (bytes.bytesize + @size - 1) / @size
      raise ArgumentError, "bytes must make 1..255 pieces" if count < 1 || count > 255

      pieces = []
      count.times do |i|
        head = "\0" * 3
        head.setbyte(0, @message)
        head.setbyte(1, i)
        head.setbyte(2, count)
        pieces << head + bytes.byteslice(i * @size, @size)
      end
      @message = (@message + 1) & 255
      pieces
    end
  end

  # Puts the pieces of one message after the other together. A piece of another message begins that
  # one.
  class Joiner
    def initialize
      @message = -1
      @pieces = []
    end

    # Takes the next +piece+, in any order, and returns the bytes that were split if none is missing,
    # or nil.
    def join(piece)
      return nil if piece.bytesize < 4

      message = piece.getbyte(0)
      number = piece.getbyte(1)
      count = piece.getbyte(2)
      return nil if number >= count

      if message != @message || count != @pieces.size
        @message = message
        @pieces = Array.new(count)
      end
      @pieces[number] = piece.byteslice(3, piece.bytesize - 3)
      @pieces.include?(nil) ? nil : @pieces.join
    end

    # The numbers of the pieces of this message that have not come.
    def missing
      numbers = []
      @pieces.each_with_index { |piece, i| numbers << i if piece.nil? }
      numbers
    end

    # The bytes of this message with 0s for the pieces that have not come, each as long as the longest
    # that has.
    def incomplete
      size = 0
      @pieces.each { |piece| size = piece.bytesize if piece && piece.bytesize > size }
      @pieces.map { |piece| piece || "\0" * size }.join
    end

    # The places in incomplete that such 0s are at.
    def lost
      size = 0
      @pieces.each { |piece| size = piece.bytesize if piece && piece.bytesize > size }
      places = []
      missing.each { |number| size.times { |i| places << number * size + i } }
      places
    end
  end
end
