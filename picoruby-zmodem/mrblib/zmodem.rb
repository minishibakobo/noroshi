module Zmodem
  # The kinds of headers.
  # @private
  ZRQINIT = 0
  # @private
  ZRINIT = 1
  # @private
  ZSINIT = 2
  # @private
  ZACK = 3
  # @private
  ZFILE = 4
  # @private
  ZSKIP = 5
  # @private
  ZNAK = 6
  # @private
  ZABORT = 7
  # @private
  ZFIN = 8
  # @private
  ZRPOS = 9
  # @private
  ZDATA = 10
  # @private
  ZEOF = 11
  # @private
  ZFERR = 12
  # @private
  ZCOMPL = 15
  # @private
  ZCOMMAND = 18

  # What a Sender and a Receiver have in common: the reading of what comes, what is to be sent, and
  # what to do when nothing comes. Neither has a line or a clock: a program takes the bytes from the
  # one and the milliseconds from the other.
  class Side
    # Without an answer for +timeout+ milliseconds the last question is asked again, up to +tries+
    # times.
    def initialize(timeout: 10_000, tries: 10)
      raise ArgumentError, "timeout must be 1 or more" if timeout < 1
      raise ArgumentError, "tries must be 0 or more" if tries < 0

      @timeout = timeout
      @tries = tries
      @reader = ZmodemKernel.init
      @out = ""
      @asked = ""
      @heard_at = nil
      @tried = 0
      @ending = nil
    end

    # Takes the bytes that came, or "" if none did, at the time +now+ in milliseconds.
    def receive(bytes, now)
      return if @ending

      @heard_at ||= now
      if bytes.bytesize > 0
        out = ZmodemKernel.step(@reader, bytes)
        size = @reader.bytesize
        @reader = out.byteslice(0, size)
        read_tokens(out, size, now)
      end
      return if @ending || now - @heard_at < @timeout

      @heard_at = now
      @tried += 1
      if @tried > @tries
        @ending = :failed
      else
        ask_again
      end
    end

    # The bytes to send now, or "".
    def transmit
      out = @out
      @out = ""
      out
    end

    # Whether all is said on both sides.
    def finished? = @ending == :finished

    # Whether the other side has given up or is silent.
    def failed? = @ending == :failed

    private

    def read_tokens(out, at, now)
      while at < out.bytesize && !@ending
        letter = out.getbyte(at)
        if letter == 72
          heard(now)
          header(out.getbyte(at + 1), number(out, at + 2), out.getbyte(at + 5))
          at += 6
        elsif letter == 68
          heard(now)
          size = number(out, at + 2)
          piece(out.byteslice(at + 6, size), out.getbyte(at + 1))
          at += 6 + size
        elsif letter == 69
          garbled
          at += 1
        else
          @ending = :failed
        end
      end
    end

    def heard(now)
      @heard_at = now
      @tried = 0
    end

    def number(bytes, at)
      # nothing here is at 2**30 or beyond, and more would not fit into 32 bits
      high = bytes.getbyte(at + 3)
      high = 64 if high > 64
      bytes.getbyte(at) + (bytes.getbyte(at + 1) << 8) + (bytes.getbyte(at + 2) << 16) + (high << 24)
    end

    # Sends +bytes+ now, and again if no answer comes.
    def ask(bytes)
      @asked = bytes
      @out << bytes
    end

    def ask_again
      @out << @asked
    end
  end

  # Sends one file. What it sends of the file it asks for by its position, so the file may be read in
  # pieces, and again from the middle.
  class Sender < Side
    # +name+ has no directories. +size+ is that of the file.
    def initialize(name:, size:, timeout: 10_000, tries: 10)
      super(timeout: timeout, tries: tries)
      raise ArgumentError, "name must have 1..200 bytes" if name.bytesize < 1 || name.bytesize > 200
      raise ArgumentError, "size must be 0...2**30" if size < 0 || size >= 1 << 30

      name.each_byte do |byte|
        raise ArgumentError, "name must have no controls, / or \\" if byte < 32 || byte == 47 || byte == 92
      end
      @name = name
      @size = size
      @phase = :hello
      @wanted = nil
      @wide = false
      @all = false
      @window = 0
      @unanswered = 0
      @skipped = false
      ask(ZmodemKernel.hex_header(ZRQINIT, 0))
    end

    # The position from which data is to be given next, or nil if none is.
    def wanted = @wanted

    # Whether the receiver did not want the file.
    def skipped? = @skipped

    # Takes the next +bytes+ of the file from the position wanted, 1 to 1024 or "" for a file that has
    # none.
    def give(bytes)
      raise ArgumentError, "no data is wanted" unless @wanted
      raise ArgumentError, "data must have 1..1024 bytes" if bytes.bytesize > 1024 || (bytes.bytesize == 0 && @wanted < @size)
      raise ArgumentError, "data beyond the size of the file" if @wanted + bytes.bytesize > @size

      @wanted += bytes.bytesize
      @unanswered += bytes.bytesize
      if @wanted == @size
        @out << ZmodemKernel.data(bytes, 104, @wide, @all)
        @wanted = nil
        @phase = :end
        ask(ZmodemKernel.hex_header(ZEOF, @size))
      elsif @window > 0 && @unanswered + 1024 > @window
        # the receiver has room for no more until it answers
        @at = @wanted
        @wanted = nil
        @phase = :wait
        ask(ZmodemKernel.data(bytes, 107, @wide, @all))
      else
        @out << ZmodemKernel.data(bytes, 105, @wide, @all)
      end
    end

    private

    # +last+ is the highest byte of +position+, which has flags in some kinds.
    def header(kind, position, last)
      case kind
      when ZRINIT then ready(position, last)
      when ZRPOS then data_from(position)
      when ZACK
        data_from(@at) if @phase == :wait && position == @at
      when ZSKIP
        if @phase == :offer || @phase == :data || @phase == :wait || @phase == :end
          @skipped = true
          say_goodbye
        end
      when ZNAK then ask_again
      when ZFIN
        if @phase == :goodbye
          @out << "OO"
          @ending = :finished
        end
      when ZABORT, ZFERR
        @ending = :failed
      end
    end

    # The receiver is ready for a file, and says what it can do: the lowest bytes of +position+ are the
    # size of its buffer, or 0 if it needs none.
    def ready(position, flags)
      if @phase == :hello || @phase == :offer
        @window = position & 65_535
        @wide = flags & 32 != 0
        @all = flags & 64 != 0
        @phase = :offer
        about = "#{@name}\0#{@size}\0"
        # the last byte of a header says that the file is binary
        ask(ZmodemKernel.header(ZFILE, 1 << 24, @wide, @all) + ZmodemKernel.data(about, 107, @wide, @all))
      elsif @phase == :end
        say_goodbye
      end
    end

    def data_from(position)
      return if @phase == :hello || @phase == :goodbye

      if position > @size
        @ending = :failed
        return
      end
      # what was to be sent from elsewhere is not
      @out = ZmodemKernel.header(ZDATA, position, @wide, @all)
      @phase = :data
      @wanted = position
      @unanswered = 0
    end

    def say_goodbye
      @wanted = nil
      @phase = :goodbye
      ask(ZmodemKernel.hex_header(ZFIN, 0))
    end

    # A receiver sends no data.
    def piece(_bytes, _letter) = nil

    # A wrong header: the other side asks again when nothing comes.
    def garbled = nil

    def ask_again
      # while it sends, nothing has to come
      super unless @phase == :data
    end
  end

  # Receives files. It says what is offered, and a program says from where on it wants it.
  class Receiver < Side
    # The file that is offered or comes: its name without directories, and its size or nil if that is
    # not told.
    attr_reader :name, :size

    # The position up to which the file has come.
    attr_reader :position

    def initialize(timeout: 10_000, tries: 10)
      super(timeout: timeout, tries: tries)
      @phase = :hello
      @name = nil
      @size = nil
      @data = ""
      @position = 0
      @complete = false
      @expected = nil
      @lost = false
      # it can receive while it writes a file, and check values of 32 bits
      ask(ZmodemKernel.hex_header(ZRINIT, 0x23 << 24))
    end

    # Whether a file is offered that was neither accepted nor skipped.
    def offered? = @phase == :offer

    # Wants the file from +position+ on, more than 0 for one that has come in part before.
    def accept(position = 0)
      raise ArgumentError, "no file is offered" unless offered?
      raise ArgumentError, "position must be 0...2**30" if position < 0 || position >= 1 << 30

      @position = position
      @phase = :data
      @lost = false
      ask(ZmodemKernel.hex_header(ZRPOS, position))
    end

    # Does not want the file.
    def skip
      raise ArgumentError, "no file is offered" unless offered?

      @phase = :between
      ask(ZmodemKernel.hex_header(ZSKIP, 0))
    end

    # The data that has come since the last call. It is right and in order.
    def data
      data = @data
      @data = ""
      data
    end

    # Whether the last file accepted has come to its end.
    def complete? = @complete

    private

    def header(kind, position, _last)
      @expected = nil
      case kind
      when ZRQINIT then ask_again if @phase == :hello
      when ZSINIT, ZFILE, ZCOMMAND then @expected = kind
      when ZDATA
        return if @phase != :data

        if position == @position
          @lost = false
          @expected = ZDATA
        else
          lose
        end
      when ZEOF
        if @phase == :data
          if position == @position
            @phase = :complete
            @complete = true
            ask(ZmodemKernel.hex_header(ZRINIT, 0x23 << 24))
          else
            lose
          end
        elsif @phase == :complete
          ask_again
        end
      when ZFIN
        @out << ZmodemKernel.hex_header(ZFIN, 0)
        @ending = :finished
      when ZNAK then ask_again
      when ZABORT, ZFERR
        @ending = :failed
      end
    end

    def piece(bytes, letter)
      case @expected
      when ZDATA
        @data << bytes
        @position += bytes.bytesize
        @asked = ZmodemKernel.hex_header(ZRPOS, @position)
        @out << ZmodemKernel.hex_header(ZACK, @position) if letter == 106 || letter == 107
      when ZFILE then offer(bytes)
      when ZSINIT
        @out << ZmodemKernel.hex_header(ZACK, 0)
      when ZCOMMAND
        # nothing is done, and that it failed is said
        @out << ZmodemKernel.hex_header(ZCOMPL, 1)
      end
    end

    # What the first piece after ZFILE tells of a file: its name, a 0, and its size in digits.
    def offer(bytes)
      if @phase == :data || @phase == :offer
        # the answer was lost, or is still to be given
        ask_again if @phase == :data
        return
      end

      ends = 0
      from = 0
      while ends < bytes.bytesize && bytes.getbyte(ends) != 0
        byte = bytes.getbyte(ends)
        ends += 1
        from = ends if byte == 47 || byte == 92 || byte == 58
      end
      name = bytes.byteslice(from, ends - from)
      # a name that names a directory, or no file
      name = "unnamed" if name == "" || name == "." || name == ".."
      @name = name
      @size = nil
      i = ends + 1
      while i < bytes.bytesize && bytes.getbyte(i) >= 48 && bytes.getbyte(i) <= 57
        size = (@size || 0) * 10 + bytes.getbyte(i) - 48
        @size = size < 1 << 30 ? size : 1 << 30
        i += 1
      end
      @complete = false
      @phase = :offer
      # nothing is asked until the program has decided
      @asked = ""
    end

    def garbled
      if @phase == :data
        lose
      elsif @phase != :offer
        @out << ZmodemKernel.hex_header(ZNAK, 0)
      end
    end

    # Data is missing: what comes counts again from the header that begins at the position.
    def lose
      @expected = nil
      return if @lost

      @lost = true
      ask(ZmodemKernel.hex_header(ZRPOS, @position))
    end
  end
end
