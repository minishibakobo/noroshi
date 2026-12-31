class ZmodemTest < Picotest::Test
  # Headers as every implementation sends them.
  ZRQINIT = "**\x18B00000000000000\r\x8A\x11"
  ZRINIT = "**\x18B0100000023be50\r\x8A\x11"
  ZFIN = "**\x18B0800000000022d\r\x8A"

  def bytes(size)
    seed = 362_436_069
    out = "\0" * size
    size.times do |i|
      seed = 18_000 * (seed & 65_535) + (seed >> 16)
      out.setbyte(i, seed & 255)
    end
    out
  end

  def byte(value)
    out = "\0" * 1
    out.setbyte(0, value)
    out
  end

  # The tokens in +input+, read in pieces of +size+ bytes, as [letter, number, bytes].
  def tokens(input, size = 100_000)
    state = ZmodemKernel.init
    out = ""
    at = 0
    while at < input.bytesize
      got = ZmodemKernel.step(state, input.byteslice(at, size))
      state = got.byteslice(0, state.bytesize)
      out << got.byteslice(state.bytesize, got.bytesize)
      at += size
    end
    list = []
    i = 0
    while i < out.bytesize
      case out.byteslice(i, 1)
      when "H"
        list << [:header, out.getbyte(i + 1), number(out, i + 2)]
        i += 6
      when "D"
        length = number(out, i + 2)
        list << [:data, out.getbyte(i + 1), out.byteslice(i + 6, length)]
        i += 6 + length
      else
        list << (out.byteslice(i, 1) == "E" ? :wrong : :cancelled)
        i += 1
      end
    end
    list
  end

  def number(bytes, at)
    bytes.getbyte(at) + (bytes.getbyte(at + 1) << 8) + (bytes.getbyte(at + 2) << 16) + (bytes.getbyte(at + 3) << 24)
  end

  # Lets +sender+ give +data+ to +receiver+, with what goes to it changed by the block. Returns what
  # came. It ends after a second without a word from either, but for the time they wait.
  def carry(data, sender, receiver, from: 0)
    got = data.byteslice(0, from)
    now = 0
    count = 0
    until (sender.finished? || sender.failed?) && (receiver.finished? || receiver.failed?)
      count += 1
      return "no end" if count > 400

      sender.give(data.byteslice(sender.wanted, 1024)) if sender.wanted
      out = sender.transmit
      out = yield(out, count) if block_given?
      now += out == "" ? 1000 : 1
      receiver.receive(out, now)
      receiver.accept(from) if receiver.offered?
      got << receiver.data
      sender.receive(receiver.transmit, now)
    end
    got
  end

  def sender(data, name = "a.bin", **settings)
    Zmodem::Sender.new(name: name, size: data.bytesize, **settings)
  end

  def test_the_headers_everyone_sends
    assert_equal ZRQINIT, ZmodemKernel.hex_header(0, 0)
    assert_equal ZRINIT, ZmodemKernel.hex_header(1, 0x23 << 24)
    assert_equal ZFIN, ZmodemKernel.hex_header(8, 0)
    # no XON after ZACK
    assert_equal "\r\x8A", ZmodemKernel.hex_header(3, 7).byteslice(18, 9)
    assert_equal ZRQINIT, sender("x").transmit
    assert_equal ZRINIT, Zmodem::Receiver.new.transmit
  end

  def test_check_values
    # CRC-32 of 123456789 is CBF43926, and CRC-16/XMODEM 31C3; the last one is taken as the letter
    wide = ZmodemKernel.data("12345678", 57, true, false)
    assert_equal "12345678\x189" + "\x26\x39\xF4\xCB", wide
    assert_equal "12345678\x189" + "\x31\xC3", ZmodemKernel.data("12345678", 57, false, false)
  end

  def test_what_is_escaped
    every = "\0" * 256
    256.times { |i| every.setbyte(i, i) }
    [[false, 9], [true, 65]].each do |all, count|
      escaped = ZmodemKernel.data(every, 107, false, all)
      # the bytes, a ZDLE before some, the letter with its ZDLE and the check value
      assert(escaped.bytesize >= 256 + count + 4 && escaped.bytesize <= 256 + count + 6)
      sent = ZmodemKernel.header(4, 0, false, all) + escaped
      assert_equal [[:header, 4, 0], [:data, 107, every]], tokens(sent)
      # nothing a line may take for itself is left
      left = 0
      sent.each_byte { |b| left += 1 if [16, 17, 19, 13].include?(b & 127) || (all && b & 127 < 32 && b != 24) }
      assert_equal 0, left
    end
  end

  def test_all_kinds_of_headers_in_pieces
    [1, 2, 3, 1000].each do |size|
      input = "noise*" + ZmodemKernel.hex_header(9, 0x123456) + "**" + ZmodemKernel.header(11, 0x7F131811, false, false) +
              "*\x18x" + ZmodemKernel.header(11, 0x7F131811, true, true) + "*\x18"
      assert_equal [[:header, 9, 0x123456], [:header, 11, 0x7F131811], [:header, 11, 0x7F131811]], tokens(input, size)
    end
  end

  def test_data_of_all_letters_in_pieces
    data = bytes(300)
    [false, true].each do |wide|
      input = ZmodemKernel.header(10, 5, wide, false) + ZmodemKernel.data(data, 105, wide, false) + ZmodemKernel.data("x", 106, wide, false) +
              ZmodemKernel.data("", 104, wide, false) + ZmodemKernel.hex_header(11, 6) +
              ZmodemKernel.header(4, 0, wide, false) + ZmodemKernel.data("y", 107, wide, false) + "x\x18h1234"
      expected = [[:header, 10, 5], [:data, 105, data], [:data, 106, "x"], [:data, 104, ""], [:header, 11, 6], [:header, 4, 0], [:data, 107, "y"]]
      [1, 7, 1000].each { |size| assert_equal expected, tokens(input, size) }
    end
  end

  def test_the_kinds_that_data_follows
    piece = ZmodemKernel.data("x", 107, true, false)
    16.times do |kind|
      count = tokens(ZmodemKernel.header(kind, 0, true, false) + piece).size
      assert_equal [2, 4, 10].include?(kind) ? 2 : 1, count
    end
    assert_equal 2, tokens(ZmodemKernel.header(18, 0, true, false) + piece).size
    # after a header in hexadecimal it has a check value of 16 bits
    piece = ZmodemKernel.data("x", 107, false, false)
    ["", "\x11"].each do |flow|
      line = ZmodemKernel.hex_header(2, 0).byteslice(0, 20) + flow
      [1, 100].each { |size| assert_equal [[:header, 2, 0], [:data, 107, "x"]], tokens(line + piece, size) }
    end
    assert_equal [[:header, 9, 0]], tokens(ZmodemKernel.hex_header(9, 0) + piece)
  end

  def test_the_line_may_put_in_flow_control
    header = ZmodemKernel.header(10, 5, true, false)
    piece = ZmodemKernel.data("hello", 107, true, false)
    mixed = ""
    (header.byteslice(3, 99) + piece).each_byte { |b| mixed << byte(b) << (b == 24 ? "" : "\x11\x93") }
    assert_equal [[:header, 10, 5], [:data, 107, "hello"]], tokens(header.byteslice(0, 3) + mixed)
  end

  def test_deletes_may_be_escaped
    raw = ZmodemKernel.data("\x7F\xFFz", 107, false, false)
    assert_equal [[:header, 10, 0], [:data, 107, "\x7F\xFFz"]],
                 tokens(ZmodemKernel.header(10, 0, false, false) + "\x18l\x18m" + raw.byteslice(2, 99))
  end

  def test_wrong_check_values
    [ZmodemKernel.hex_header(9, 5), ZmodemKernel.header(9, 5, false, false), ZmodemKernel.header(9, 5, true, false)].each do |header|
      3.upto(header.bytesize - 1) do |at|
        wrong = header + ""
        wrong.setbyte(at, wrong.getbyte(at) ^ 1)
        assert_false tokens(wrong + ZmodemKernel.hex_header(1, 0)).include?([:header, 9, 5]) if at < 17 || header.getbyte(1) == 24
      end
    end
    whole = ZmodemKernel.header(10, 0, true, false) + ZmodemKernel.data("hello", 107, true, false)
    start = ZmodemKernel.header(10, 0, true, false).bytesize
    start.upto(whole.bytesize - 1) do |at|
      wrong = whole + ""
      wrong.setbyte(at, wrong.getbyte(at) ^ 4)
      assert_false tokens(wrong).include?([:data, 107, "hello"])
    end
    assert_equal [[:header, 10, 0], :wrong], tokens(whole.byteslice(0, start) + "\x18\x20")
    assert_equal [:wrong], tokens("**\x18B09000g")
  end

  def test_the_longest_data
    data = bytes(8192)
    assert_equal [[:header, 10, 0], [:data, 104, data]], tokens(ZmodemKernel.header(10, 0, true, false) + ZmodemKernel.data(data, 104, true, false))
    assert_equal [[:header, 10, 0], :wrong], tokens(ZmodemKernel.header(10, 0, true, false) + "a" * 8193)
  end

  def test_five_zdle_cancel
    assert_equal [:cancelled], tokens("abc" + "\x18" * 5 + "\x08" * 5)
    assert_equal [], tokens("\x18" * 4 + "a" + "\x18" * 4)
    receiver = Zmodem::Receiver.new
    receiver.receive("\x18" * 8, 0)
    assert_equal [true, false], [receiver.failed?, receiver.finished?]
  end

  def test_files_of_many_sizes
    [0, 1, 1023, 1024, 1025, 5000].each do |size|
      data = bytes(size)
      from = sender(data)
      to = Zmodem::Receiver.new
      assert(carry(data, from, to) == data)
      assert_equal [true, true, true, size, size, "a.bin"], [from.finished?, to.finished?, to.complete?, to.position, to.size, to.name]
      assert_equal [false, false, false], [from.failed?, to.failed?, from.skipped?]
    end
  end

  def test_from_the_middle_on
    data = bytes(5000)
    [1, 1024, 4999, 5000].each do |from|
      one = sender(data)
      assert(carry(data, one, Zmodem::Receiver.new, from: from) == data)
    end
  end

  def test_bytes_that_change_or_get_lost
    data = bytes(4000)
    seed = 1
    [[30, 0], [0, 30]].each do |flip, lose|
      got = carry(data, sender(data), Zmodem::Receiver.new) do |out, _|
        through = ""
        out.each_byte do |b|
          seed = (seed * 1103 + 12_345) % 1_048_573
          b ^= 8 if seed % 10_000 < flip
          through << byte(b) unless (seed >> 3) % 10_000 < lose
        end
        through
      end
      assert(got == data)
    end
  end

  def test_a_word_cut_short_is_said_again
    data = bytes(3000)
    12.times do |lost|
      assert(carry(data, sender(data), Zmodem::Receiver.new) { |out, count| count == lost + 1 ? out.byteslice(0, out.bytesize / 2) : out } == data)
    end
  end

  def test_the_answers_lost_are_asked_for_again
    data = bytes(3000)
    8.times do |lost|
      from = sender(data)
      to = Zmodem::Receiver.new
      got = ""
      now = 0
      200.times do |count|
        from.give(data.byteslice(from.wanted, 1024)) if from.wanted
        now += 500
        to.receive(from.transmit, now)
        to.accept if to.offered?
        got << to.data
        answer = to.transmit
        from.receive(count == lost ? "" : answer, now)
      end
      assert(got == data)
      assert(to.complete?)
    end
  end

  def test_silence
    [sender("x", timeout: 100, tries: 2), Zmodem::Receiver.new(timeout: 100, tries: 2)].each do |side|
      first = side.transmit
      side.receive("", 1000)
      side.receive("", 1099)
      assert_equal "", side.transmit
      side.receive("", 1100)
      assert_equal first, side.transmit
      side.receive("", 1199)
      assert_equal "", side.transmit
      side.receive("", 1200)
      assert_equal first, side.transmit
      assert_false side.failed?
      side.receive("", 1300)
      assert_equal "", side.transmit
      assert(side.failed?)
    end
  end

  def test_a_word_ends_the_silence
    receiver = Zmodem::Receiver.new(timeout: 100, tries: 1)
    receiver.receive("", 0)
    10.times do |i|
      receiver.receive("", i * 150 + 100)
      receiver.receive(ZRQINIT, i * 150 + 150)
    end
    assert_false receiver.failed?
    receiver.transmit
    # the last word was at 1500
    receiver.receive("", 1599)
    assert_equal "", receiver.transmit
  end

  def test_the_patience_by_default
    [sender("x"), Zmodem::Receiver.new].each do |side|
      side.transmit
      side.receive("", 0)
      side.receive("", 9_999)
      assert_equal "", side.transmit
      10.times do |i|
        side.receive("", (i + 1) * 10_000)
        assert_false side.transmit == "" || side.failed?
      end
      side.receive("", 110_000)
      assert(side.failed?)
    end
  end

  def test_digits_with_a_parity_bit
    line = ZRINIT + ""
    14.times { |i| line.setbyte(4 + i, line.getbyte(4 + i) | 128) }
    assert_equal tokens(ZRINIT), tokens(line)
  end

  def test_a_letter_that_is_no_digit
    # : comes after 9 and would count as 10, which is a
    line = ZmodemKernel.hex_header(9, 10)
    line.setbyte(7, 58)
    assert_equal [[:header, 9, 10]], tokens(ZmodemKernel.hex_header(9, 10))
    assert_equal :wrong, tokens(line)[0]
  end

  def test_a_header_begins_with_its_own_star
    header = ZmodemKernel.header(4, 0, false, false)
    data = ZmodemKernel.data("abc", 104, false, false)
    start = ZmodemKernel.header(10, 0, false, false)
    whole = tokens(start + data + header)
    assert_equal [:header, 4, 0], whole[2]
    assert_equal whole[0, 2], tokens(start + data + header.byteslice(1, header.bytesize))
  end

  def test_positions_of_four_bytes
    from = ready((1 << 30) - 1, 0x20)
    from.receive(ZmodemKernel.hex_header(9, 0x3A020304), 0)
    assert_equal 0x3A020304, from.wanted
    # the bytes of 0xFF000000, which is more than 32 bits with a sign hold
    from.receive(ZmodemKernel.hex_header(9, -(1 << 24)), 0)
    assert_equal [nil, true], [from.failed? ? nil : from.wanted, from.failed?]
  end

  def test_a_file_that_is_not_wanted
    from = sender("hello")
    to = Zmodem::Receiver.new
    5.times do |i|
      to.receive(from.transmit, i)
      to.skip if to.offered?
      from.receive(to.transmit, i)
    end
    to.receive(from.transmit, 9)
    assert_equal [true, true, true, false], [from.skipped?, from.finished?, to.finished?, to.complete?]
  end

  # A receiver that has been offered a file with the words +about+.
  def offered(about)
    receiver = Zmodem::Receiver.new
    receiver.receive(ZmodemKernel.header(4, 0, true, false) + ZmodemKernel.data(about, 107, true, false), 0)
    receiver.transmit
    receiver
  end

  def test_what_is_told_of_a_file
    [["a.txt\0" + "123 0 0 0\0", "a.txt", 123], ["a.txt\0", "a.txt", nil], ["a.txt", "a.txt", nil], ["a.txt\0x", "a.txt", nil],
     ["a b.txt\0" + "7\0", "a b.txt", 7], ["のろし\0" + "7\0", "のろし", 7], ["a\0" + "99999999999\0", "a", 1 << 30],
     ["../../etc/passwd\0" + "1", "passwd", 1], ["C:\\x\\y.z\0", "y.z", nil], ["C:x.y\0" + "12:3", "x.y", 12], ["b\0" + "2000000000", "b", 1 << 30], ["/", "unnamed", nil], ["", "unnamed", nil], ["a/..\0", "unnamed", nil],
     [".\0", "unnamed", nil]].each do |about, name, size|
      receiver = offered(about)
      assert_equal [true, name, size], [receiver.offered?, receiver.name, receiver.size]
    end
  end

  def test_an_offer_waits_for_the_program
    receiver = offered("a\0" + "5\0")
    receiver.receive("", 10_000)
    assert_equal "", receiver.transmit
    receiver.receive(ZmodemKernel.header(4, 0, true, false) + ZmodemKernel.data("a\0" + "5\0", 107, true, false), 10_001)
    assert_equal ["", true], [receiver.transmit, receiver.offered?]
    receiver.accept(3)
    assert_equal ZmodemKernel.hex_header(9, 3), receiver.transmit
    assert_equal [false, 3], [receiver.offered?, receiver.position]
    # offered again, as the answer was lost
    receiver.receive(ZmodemKernel.header(4, 0, true, false) + ZmodemKernel.data("a\0" + "5\0", 107, true, false), 10_002)
    assert_equal ZmodemKernel.hex_header(9, 3), receiver.transmit
  end

  def data_from(position, bytes, letter = 104)
    ZmodemKernel.header(10, position, true, false) + ZmodemKernel.data(bytes, letter, true, false)
  end

  def test_data_from_elsewhere_is_asked_for_again
    receiver = offered("a\0" + "10\0")
    receiver.accept
    receiver.transmit
    receiver.receive(data_from(0, "hello"), 0)
    assert_equal ["hello", 5, ""], [receiver.data, receiver.position, receiver.transmit]
    # once is enough until it comes
    receiver.receive(data_from(7, "xxx") + data_from(7, "xxx") + ZmodemKernel.hex_header(11, 10), 1)
    assert_equal ["", 5, ZmodemKernel.hex_header(9, 5)], [receiver.data, receiver.position, receiver.transmit]
    receiver.receive(data_from(5, "world") + ZmodemKernel.hex_header(11, 10), 2)
    assert_equal ["world", true, ZRINIT], [receiver.data, receiver.complete?, receiver.transmit]
    receiver.receive(ZmodemKernel.hex_header(11, 10), 3)
    assert_equal ZRINIT, receiver.transmit
  end

  def test_the_letters_that_want_an_answer
    [[104, false], [105, false], [106, true], [107, true]].each do |letter, answered|
      receiver = offered("a\0" + "10\0")
      receiver.accept
      receiver.transmit
      receiver.receive(data_from(0, "hello", letter), 0)
      assert_equal answered ? ZmodemKernel.hex_header(3, 5) : "", receiver.transmit
    end
  end

  def test_two_files_one_after_the_other
    receiver = offered("a\0" + "1\0")
    receiver.accept
    receiver.receive(data_from(0, "x") + ZmodemKernel.hex_header(11, 1), 0)
    assert_equal ["x", true], [receiver.data, receiver.complete?]
    receiver.receive(ZmodemKernel.header(4, 0, false, false) + ZmodemKernel.data("b\0" + "2\0", 107, false, false), 1)
    assert_equal [true, "b", 2, false], [receiver.offered?, receiver.name, receiver.size, receiver.complete?]
    receiver.accept
    receiver.receive(data_from(0, "yz") + ZmodemKernel.hex_header(11, 2) + ZFIN, 2)
    assert_equal ["yz", true, true], [receiver.data, receiver.complete?, receiver.finished?]
    assert_equal (ZmodemKernel.hex_header(9, 0) + ZRINIT) * 2 + ZFIN, receiver.transmit
  end

  def test_commands_are_not_run
    receiver = Zmodem::Receiver.new
    receiver.transmit
    receiver.receive(ZmodemKernel.header(18, 0, true, false) + ZmodemKernel.data("rm x\0", 107, true, false), 0)
    assert_equal ZmodemKernel.hex_header(15, 1), receiver.transmit
    receiver.receive(ZmodemKernel.header(2, 0, true, false) + ZmodemKernel.data("\x03\0", 107, true, false), 0)
    assert_equal ZmodemKernel.hex_header(3, 0), receiver.transmit
    receiver.receive("**\x18B09x", 0)
    assert_equal ZmodemKernel.hex_header(6, 0), receiver.transmit
  end

  # A sender that has been answered with a ZRINIT of +flags+ and a buffer of +window+ bytes.
  def ready(size, flags, window = 0)
    from = Zmodem::Sender.new(name: "a", size: size)
    from.transmit
    from.receive(ZmodemKernel.hex_header(1, (flags << 24) + window), 0)
    from
  end

  def test_a_receiver_that_can_do_less
    # check values of 16 bits, and all controls escaped
    assert_equal ZmodemKernel.header(4, 1 << 24, false, true) + ZmodemKernel.data("a\0" + "5\0", 107, false, true), ready(5, 0x43).transmit
    assert_equal ZmodemKernel.header(4, 1 << 24, true, false) + ZmodemKernel.data("a\0" + "5\0", 107, true, false), ready(5, 0x20).transmit
  end

  def test_a_receiver_with_a_small_buffer
    from = ready(5000, 0x20, 2048)
    from.transmit
    from.receive(ZmodemKernel.hex_header(9, 0), 0)
    from.give("a" * 1024)
    assert_equal 1024, from.wanted
    from.give("b" * 1024)
    assert_nil from.wanted
    assert_equal [[:header, 10, 0], [:data, 105, "a" * 1024], [:data, 107, "b" * 1024]], tokens(from.transmit)
    from.receive(ZmodemKernel.hex_header(3, 5), 0)
    assert_nil from.wanted
    from.receive(ZmodemKernel.hex_header(3, 2048), 0)
    assert_equal [2048, [[:header, 10, 2048]]], [from.wanted, tokens(from.transmit)]
    # there is room for two again
    from.give("c" * 1024)
    assert_equal 3072, from.wanted
  end

  def test_what_a_receiver_wants_again
    from = ready(3000, 0x20)
    from.receive(ZmodemKernel.hex_header(9, 0), 0)
    from.give("a" * 1024)
    from.receive(ZmodemKernel.hex_header(9, 512), 0)
    # what was not sent yet is not sent any more
    assert_equal [512, [[:header, 10, 512]]], [from.wanted, tokens(from.transmit)]
    from.receive(ZmodemKernel.hex_header(9, 3001), 0)
    assert(from.failed?)
  end

  def test_the_other_side_gives_up
    [7, 12].each do |kind|
      from = ready(5, 0x20)
      from.receive(ZmodemKernel.hex_header(kind, 0), 0)
      assert(from.failed?)
      to = offered("a\0" + "5\0")
      to.receive(ZmodemKernel.hex_header(kind, 0), 0)
      assert(to.failed?)
    end
  end

  def test_a_word_to_say_again
    from = sender("x")
    from.transmit
    from.receive(ZmodemKernel.hex_header(6, 0), 0)
    assert_equal ZRQINIT, from.transmit
    to = Zmodem::Receiver.new
    to.transmit
    to.receive(ZmodemKernel.hex_header(6, 0), 0)
    assert_equal ZRINIT, to.transmit
  end

  def test_uses_that_cannot_be_raise
    from = sender("hello")
    assert_raise(ArgumentError) { from.give("x") }
    from = ready(5, 0x20)
    from.receive(ZmodemKernel.hex_header(9, 0), 0)
    ["", "x" * 6].each { |data| assert_raise(ArgumentError) { from.give(data) } }
    from = ready(5000, 0x20)
    from.receive(ZmodemKernel.hex_header(9, 0), 0)
    assert_raise(ArgumentError) { from.give("x" * 1025) }
    to = Zmodem::Receiver.new
    assert_raise(ArgumentError) { to.accept }
    assert_raise(ArgumentError) { to.skip }
    [-1, 1 << 30].each { |position| assert_raise(ArgumentError) { offered("a\0").accept(position) } }
    ["", "a/b", "a\\b", "a\0b", "a\nb", "x" * 201].each { |name| assert_raise(ArgumentError) { Zmodem::Sender.new(name: name, size: 1) } }
    [-1, 1 << 30].each { |size| assert_raise(ArgumentError) { Zmodem::Sender.new(name: "a", size: size) } }
    [{ timeout: 0 }, { tries: -1 }].each do |settings|
      assert_raise(ArgumentError) { Zmodem::Receiver.new(**settings) }
      assert_raise(ArgumentError) { sender("x", **settings) }
    end
    Zmodem::Sender.new(name: "x" * 200, size: (1 << 30) - 1, timeout: 1, tries: 0)
  end

  def test_a_byte_at_a_time
    receiver = offered("a\0" + "5\0")
    receiver.accept
    receiver.transmit
    (data_from(0, "hello") + ZmodemKernel.hex_header(11, 5) + ZFIN).each_byte { |b| receiver.receive(byte(b), 0) }
    assert_equal ["hello", true, true], [receiver.data, receiver.complete?, receiver.finished?]
    # nothing changes the end
    receiver.receive("\x18" * 5, 1)
    receiver.receive("", 1_000_000)
    assert_equal [true, false], [receiver.finished?, receiver.failed?]
    receiver = Zmodem::Receiver.new
    5.times { receiver.receive("\x18", 0) }
    assert(receiver.failed?)
  end

  def test_a_receiver_at_the_start
    receiver = Zmodem::Receiver.new
    assert_equal [nil, nil, 0, false, false, ""], [receiver.name, receiver.size, receiver.position, receiver.complete?, receiver.offered?, receiver.data]
    receiver.transmit
    receiver.receive(ZRQINIT, 0)
    assert_equal ZRINIT, receiver.transmit
    receiver = offered("a\0" + "5\0")
    receiver.accept
    receiver.transmit
    receiver.receive(ZRQINIT, 0)
    assert_equal "", receiver.transmit
  end

  def test_the_first_data_can_be_wrong
    receiver = offered("a\0" + "5\0")
    receiver.accept
    receiver.transmit
    receiver.receive(data_from(3, "lo"), 0)
    assert_equal ["", ZmodemKernel.hex_header(9, 0)], [receiver.data, receiver.transmit]
    # the same again for the next file
    receiver.receive(data_from(0, "hello") + ZmodemKernel.hex_header(11, 5), 0)
    receiver.receive(ZmodemKernel.header(4, 0, true, false) + ZmodemKernel.data("b\0", 107, true, false), 0)
    receiver.data
    receiver.accept
    receiver.transmit
    receiver.receive("*\x18C" + "x" * 9 + data_from(1, "x"), 0)
    assert_equal ["", ZmodemKernel.hex_header(9, 0)], [receiver.data, receiver.transmit]
  end

  def test_the_file_after_one_that_is_not_wanted
    receiver = offered("a\0" + "5\0")
    receiver.skip
    assert_equal [ZmodemKernel.hex_header(5, 0), false], [receiver.transmit, receiver.offered?]
    # data of it all the same is nothing
    receiver.receive(data_from(0, "hello\0" + "5\0"), 0)
    assert_equal [false, "", ""], [receiver.offered?, receiver.data, receiver.transmit]
    receiver.receive(ZmodemKernel.header(4, 0, true, false) + ZmodemKernel.data("b\0", 107, true, false), 0)
    assert_equal [true, "b"], [receiver.offered?, receiver.name]
  end

  def test_a_receiver_that_changes_its_mind
    skip = ZmodemKernel.hex_header(5, 0)
    from = sender("x")
    from.transmit
    from.receive(skip + ZmodemKernel.hex_header(9, 0), 0)
    assert_equal [false, nil, ""], [from.skipped?, from.wanted, from.transmit]
    # while data is sent, while an answer is waited for, and at the end
    [[5000, 0, 0], [5000, 1024, 1024], [5, 0, 5]].each do |size, window, given|
      from = ready(size, 0x20, window)
      from.receive(ZmodemKernel.hex_header(9, 0), 0)
      from.give("x" * given) if given > 0
      from.transmit
      from.receive(skip, 0)
      assert_equal [true, nil, ZmodemKernel.hex_header(8, 0)], [from.skipped?, from.wanted, from.transmit]
      # it has said goodbye
      from.receive(ZmodemKernel.hex_header(9, 0), 0)
      assert_equal [nil, ""], [from.wanted, from.transmit]
    end
  end

  def test_silence_while_data_is_sent
    from = ready(5000, 0x20)
    from.receive(ZmodemKernel.hex_header(9, 0), 0)
    from.transmit
    from.receive("", 10_000)
    assert_equal "", from.transmit
  end

  def test_a_name_with_a_space
    assert_equal "a b", carry_name("a b")
  end

  def carry_name(name)
    to = Zmodem::Receiver.new
    carry("x", Zmodem::Sender.new(name: name, size: 1), to)
    to.name
  end

  def test_what_is_no_header
    line = ZmodemKernel.hex_header(9, 5).byteslice(2, 99)
    assert_equal [], tokens(line)
    assert_equal [], tokens("a" + line)
    assert_equal [], tokens("*\x18D" + "\0" * 20)
    # after a wrong one, a whole one and the end of all a * is needed again
    ["**\x18B0x", ZmodemKernel.hex_header(1, 0).byteslice(0, 18), ZmodemKernel.header(1, 0, true, false), "*\x18C" + "x" * 9, "\x18" * 5 + "a"].each do |before|
      assert_equal 1, tokens(before + line).size
    end
    wrong = ZmodemKernel.data("x", 107, true, false)
    wrong.setbyte(0, 121)
    assert_equal [[:header, 10, 0], :wrong], tokens(ZmodemKernel.header(10, 0, true, false) + wrong + line)
    assert_equal [[:header, 10, 0], :wrong], tokens(ZmodemKernel.header(10, 0, true, false) + "\x18 " + line)
  end

  def test_the_end_of_all_within_data
    assert_equal [[:header, 10, 0], :cancelled], tokens(ZmodemKernel.header(10, 0, true, false) + "ab" + "\x18" * 5, 1)
  end
end
