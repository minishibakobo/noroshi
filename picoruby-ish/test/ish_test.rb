class IshTest < Picotest::Test
  # The file "a.txt" with "hello", as goish writes it but for the comment.
  HELLO = [
    "!!3\"!!gR!2\"DRoQO\"I->!C$oua<0!)\"H!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!9Q)v",
    "!!3\"!!gR!2\"DRoQO\"I->!C$oua<0!)\"H!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!9Q)v",
    "!!3\"!!gR!2\"DRoQO\"I->!C$oua<0!)\"H!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!9Q)v",
    "\"C9<EzC>/)!\"!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!U]!s",
    "aC\\I\\ut?r]!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!'\\,;",
    "c_c9zX4M)Wd,Fh6H{rmIWy5[_DO+w/HiYar\"}^M;iT>QKI[-8OvZGBexre,w{fnNr@{4m'}W{u3oHt"
  ].freeze

  def bytes(size, seed = 362_436_069)
    out = "\0" * size
    size.times do |i|
      seed = 18_000 * (seed & 65_535) + (seed >> 16)
      out.setbyte(i, seed & 255)
    end
    out
  end

  # The lines of +data+: a comment, 3 times the same first line, and those of the blocks.
  def lines(data, name = "sample.bin")
    Ish::Encoder.new(name: name).encode(data).split("\n")
  end

  # What a new decoder makes of +lines+: the data and how it ended.
  def read(lines, ending = "\n")
    decoder = Ish::Decoder.new
    data = decoder.decode(lines.map { |line| line + ending }.join)
    data << decoder.finish
    [data, decoder.complete? ? :complete : (decoder.failed? ? :failed : :open)]
  end

  # +lines+ without those at +lost+.
  def without(lines, *lost)
    out = []
    lines.each_with_index { |line, i| out << line unless lost.include?(i) }
    out
  end

  def test_the_lines_of_hello
    got = lines("hello", "a.txt")
    assert_equal "<<< a.txt 5 byte (jis7) [7 lines] picoruby-ish >>>", got[0]
    assert_equal HELLO, got[1, 6]
    assert_equal ["hello", :complete], read(HELLO)
  end

  def test_the_file_that_was_read
    decoder = Ish::Decoder.new
    assert_equal [nil, nil, false, false], [decoder.name, decoder.size, decoder.complete?, decoder.failed?]
    decoder.decode(HELLO[0] + "\n")
    assert_equal ["a.txt", 5, false, false], [decoder.name, decoder.size, decoder.complete?, decoder.failed?]
    assert_equal "hello", decoder.decode(HELLO[3] + "\n")
    assert(decoder.complete?)
    assert_equal ["", ""], [decoder.decode(HELLO.join("\n")), decoder.finish]
  end

  def test_every_size_around_a_line_and_a_block_comes_back
    [0, 1, 58, 59, 61, 118, 119, 3598, 3599, 3661].each do |size|
      data = bytes(size)
      assert(read(lines(data)) == [data, :complete])
      # and a block is as long as it says
      assert_equal lines(data).size, lines(data)[0].split("[")[1].to_i
    end
  end

  def test_text_cut_anywhere_gives_the_same_data
    data = bytes(700)
    text = Ish::Encoder.new(name: "x").encode(data)
    [1, 7, 79, 1000].each do |size|
      decoder = Ish::Decoder.new
      got = ""
      at = 0
      while at < text.bytesize
        got << decoder.decode(text.byteslice(at, size)) << decoder.decode("")
        at += size
      end
      assert(got == data)
      assert(decoder.complete?)
    end
  end

  def test_the_ends_of_lines_do_not_matter
    ["\r\n", "\r", " \n", "  \n", "\t \r\n", "\n\n"].each { |ending| assert_equal ["hello", :complete], read(HELLO, ending) }
    decoder = Ish::Decoder.new
    # no end of the last line
    assert_equal "", decoder.decode(HELLO[0, 4].join("\n"))
    assert_equal "hello", decoder.finish
    assert(decoder.complete?)
  end

  def test_other_lines_are_passed_over
    mail = ["From: noroshi", "", "x" * 78, "!" * 78, "x" * 300, "> " + HELLO[3], "のろし"]
    assert_equal ["hello", :complete], read(HELLO.map { |line| mail + [line] }.flatten)
  end

  def test_any_two_lines_of_a_short_block_may_be_lost
    data = bytes(200)
    # 4 lines of data and 2 of sums after a comment and 3 first lines
    whole = lines(data)
    assert_equal 10, whole.size
    4.upto(9) do |a|
      assert(read(without(whole, a)) == [data, :complete])
      (a + 1).upto(9) do |b|
        assert(read(without(whole, a, b)) == [data, :complete])
      end
    end
    # with a third one they are lost, but for those of the sums
    assert_equal ["", :failed], read(without(whole, 4, 5, 6))
    assert_equal ["", :failed], read(without(whole, 4, 5, 8))
    assert_equal ["", :failed], read(without(whole, 4, 5, 9))
    assert_equal ["", :failed], read(without(whole, 4, 8, 9))
  end

  def test_lines_lost_in_a_whole_block
    data = bytes(3600 + 50)
    whole = lines(data)
    # line n of the first block is at n + 3, and the sums are at 64 and 65
    [[4], [63], [64], [65], [4, 5], [4, 63], [33, 40], [62, 63], [50, 64], [50, 65], [64, 65]].each do |lost|
      assert(read(without(whole, *lost)) == [data, :complete])
    end
    # two in each block
    assert(read(without(whole, 10, 20, 66, 67)) == [data, :complete])
    assert_equal ["", :failed], read(without(whole, 10, 20, 30))
  end

  def test_a_changed_line_is_as_a_lost_one
    data = bytes(200)
    whole = lines(data)
    [0, 3, 4, 40, 76, 77].each do |at|
      line = whole[5]
      line = line.byteslice(0, at) + (line.byteslice(at, 1) == "A" ? "B" : "A") + line.byteslice(at + 1, 78)
      changed = whole + []
      changed[5] = line
      assert(read(changed) == [data, :complete])
      assert_equal ["", :failed], read(without(changed, 4, 6))
    end
  end

  def test_a_file_cut_short_fails_at_the_end
    whole = lines(bytes(3700))
    data, how = read(whole[0, 67])
    assert_equal [3600, :failed], [data.bytesize, how]
    assert_equal ["", :failed], read(whole[0, 4])
    assert_equal ["", :open], read(whole[0, 1])
    # the end of a block may be missing
    assert(read(whole[0, whole.size - 2]) == [bytes(3700), :complete])
    assert(read(whole[0, whole.size - 3]) == [bytes(3700).byteslice(0, 3600), :failed])
  end

  def test_another_file_ends_this_one
    data, how = read(lines(bytes(200))[0, 6] + lines("hello"))
    assert_equal ["", :failed], [data, how]
    assert(read(lines(bytes(200)) + lines("hello")) == [bytes(200), :complete])
  end

  def test_a_wrong_check_value_of_the_file_fails
    # the lines of a file under the first line of one that is as long
    mixed = lines("hello")[0, 4] + lines("jello")[4, 1]
    assert_equal ["jello", :complete], read(mixed)
    short = lines("hell")[0, 4] + lines("hello")[4, 3]
    assert_equal ["hell", :failed], read(short)
  end

  def test_names
    assert_equal "sample.bin", name_of(lines("x"))
    # without the comment 8 characters and 3 are left
    [["sample.bin", "sample.bin"], ["longer_than_8.text", "longer_t.tex"], ["a.b.c", "a.b.c"], ["README", "README"], [".profile", ".pro"],
     ["12345678.123", "12345678.123"], ["12345678.text", "12345678.tex"], ["a!b", "a!b"], ["end.", "end"]].each do |name, short|
      assert_equal name, name_of(lines("x", name))
      assert_equal short, name_of(without(lines("x", name), 0))
    end
    assert_equal "のろし.txt", name_of(lines("x", "のろし.txt"))
    # a comment on another file
    assert_equal "sample.bin", name_of(["<<< other.bin 1 byte >>>"] + without(lines("x"), 0))
    assert_equal "a.txt", name_of(["<<<", "<<< "] + HELLO)
    assert_equal "a.txt", name_of(["<<< a.tyt x >>>"] + HELLO)
    # another line that has it at the same place
    assert_equal "a.txt", name_of(["xyz a.txt2 x"] + HELLO)
    # a comment as long as a line of the file
    assert_equal "a.txt2", name_of(["<<< a.txt2 " + "x" * 67] + HELLO)
  end

  def name_of(lines)
    decoder = Ish::Decoder.new
    decoder.decode(lines.join("\n") + "\n")
    decoder.name
  end

  def test_directories_are_taken_off_a_name
    text = without(lines("x", "longer_than_8.text"), 0)
    ["../../etc/longer_than_8.text", "C:\\x\\longer_than_8.text", "/longer_than_8.text", "a:longer_than_8.text", "longer_than_8.text"].each do |path|
      assert_equal "longer_than_8.text", name_of(["<<< #{path} 1 byte >>>"] + text)
      assert_equal "longer_than_8.text", name_of(["<<< #{path}"] + text)
    end
    # and off the short one, whose second character is at 13
    [47, 58, 92].each { |byte| assert_equal ".txt", name_of([altered(HELLO[0], 13, byte)]) }
  end

  # The line of data and the two of sums of "hello", as goish writes them.
  JIS8 = [
    "25aa41c07ccab7423b2523232323232323232323232323232323232323232323232323232323232323232323232323232323" \
    "23232323232323232323232323232323232323232323232323233ad25e",
    "7863cb55a365c1c6cc2323232323232323232323232323232323232323232323232323232323232323232323232323232323" \
    "23232323232323232323232323232323232323232323232323233a5859",
    "7addb234364363bb2972b05bc9d764c1a34162c3b8b5d1c4aa54a54ba76d68c8b264c4b17147d6cbba73273961db6bd0c2a7" \
    "4ca14bb9d9d4c9b76ede387270d8d1c6b26ade4bdddbd9d6d1ccbbd025"
  ].freeze
  SJIS = [
    "25ac6b2ee6da624ccd4040404040404040404040404040404040404040404040404040404040404040404040404040404040" \
    "4040404040404040404040404040404040404040404040404077dfcb",
    "a18fb5b6d3695c49da4040404040404040404040404040404040404040404040404040404040404040404040404040404040" \
    "40404040404040404040404040404040404040404040404040ad652c",
    "a373b5b7c0bbd82cac7c7ae19ecd2ea6a658c27dc2d23edc5665a48bd1d73bbbc72c4bd48fc88ac63538683351e2a9d0e8b0" \
    "8f7353bdd6b1cdc6de9685345ce650dad2c9dab3689bac9b9b9751b4"
  ].freeze

  # Their first lines, but for the time that goish may write.
  FIRST8 = "!!3\"!!9Q!4\"P\"HQM\"I->!C$oua<0!)\"HP'T7w?!$!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!gRJI"
  FIRSTS = "!!3\"!!9Q!5\"XRoQP\"I->!C$oua<0!)\"HP'T7w?!$!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!![;/["

  def test_the_lines_of_hello_in_the_other_forms
    { jis8: JIS8, sjis: SJIS }.each do |form, expected|
      got = Ish::Encoder.new(name: "a.txt", form: form).encode("hello").split("\n")
      assert_equal "<<< a.txt 5 byte (#{form}) [7 lines] picoruby-ish >>>", got[0]
      assert_equal [(form == :jis8 ? FIRST8 : FIRSTS).byteslice(0, 32)] * 3, got[1, 3].map { |line| line.byteslice(0, 32) }
      assert_equal expected, got[4, 3].map { |line| line.bytes.map { |byte| (byte < 16 ? "0" : "") + byte.to_s(16) }.join }
      assert_equal ["hello", :complete], read(got)
      assert_equal ["hello", :complete], read(got, " \r\n")
    end
  end

  def test_blocks_in_the_other_forms
    { jis8: 66, sjis: 70 }.each do |form, line|
      # all characters are there, as each stands for something in so many lines
      data = bytes(line * line + 300)
      text = Ish::Encoder.new(name: "a.bin", form: form).encode(data).split("\n")
      assert_equal 4 + line + 2 + 5 + 2, text.size
      assert_equal [data, :complete], read(text)
      # any two lines of a block, and a first line in the middle
      [[4, 5], [30, 4 + line], [5, 5 + line], [40, 8 + line]].each do |a, b|
        assert_equal [data, :complete], read(without(text, a, b).insert(20, text[1]))
      end
      assert_equal ["", :failed], read(without(text, 10, 20, 30))
      # a character that is none, and one that is another
      [35, 200].each { |place| assert_equal [data, :complete], read(text[0, 9] + [changed(text[9], place % 78)] + text[10, text.size]) }
    end
  end

  # A sum over the lines of two blocks, which goish writes too: every character is in them.
  def test_the_characters_of_the_other_forms
    { jis8: 39116, sjis: 15021 }.each do |form, expected|
      sum = 7
      Ish::Encoder.new(name: "a", form: form).encode(bytes(8000)).each_byte { |byte| sum = (sum * 31 + byte) % 65_521 }
      assert_equal expected, sum
    end
  end

  def test_another_file_ends_a_block_of_the_other_forms
    { jis8: 66, sjis: 70 }.each do |form, line|
      whole = Ish::Encoder.new(name: "a", form: form).encode(bytes(200)).split("\n")
      # without the third line of data and the last sums
      assert_equal [bytes(200), :complete], read(without(whole, 6, whole.size - 1) + lines("hello"))
      decoder = Ish::Decoder.new
      got = decoder.decode(without(whole, 6, whole.size - 1).join("\n") + "\n")
      assert_equal "", got
      got = decoder.decode(lines("hello")[1] + "\n")
      assert_equal [bytes(200), true], [got, decoder.complete?]
      assert(line > 60)
    end
  end

  # An empty file in pieces is one piece.
  def test_the_ends_of_pieces
    whole = Ish::Encoder.new(name: "a").encode("")
    assert(Ish::Encoder.new(name: "a", size: 0).encode("") == whole)
  end

  def test_lines_of_the_other_forms_that_come_twice
    { jis8: 66, sjis: 70 }.each do |form, line|
      data = bytes(line * line + 100)
      text = Ish::Encoder.new(name: "a", form: form).encode(data).split("\n")
      assert_equal [data, :complete], read(text.map { |one| [one, one] }.flatten)
    end
  end

  def test_a_line_of_data_in_another_form_is_passed_over
    text = Ish::Encoder.new(name: "a", form: :jis8).encode(bytes(200)).split("\n")
    assert_equal [bytes(200), :complete], read(text.insert(5, HELLO[3]))
  end

  def test_the_lines_of_a_block_come_when_it_is_full
    encoder = Ish::Encoder.new(name: "a", size: 8000)
    head = encoder.encode("")
    assert_equal 4, head.split("\n").size
    assert_equal "", encoder.encode(bytes(3599))
    assert_equal 62, encoder.encode("a").split("\n").size
    assert_equal 62, encoder.encode(bytes(3700)).split("\n").size
  end

  def test_many_lines_of_the_other_forms
    return assert(true) unless IshKernel.respond_to?(:read_line)

    [67, 71].each do |l|
      wrong = 0
      300.times do |i|
        line = bytes(l, i + 1) + "\0\0"
        IshKernel.seal(line, l)
        text = IshKernel.write_line(line, l)
        wrong += 1 if text.bytesize != IshKernel.width(l) + 1 || IshKernel.read_line(text, 0, l) != line
      end
      assert_equal 0, wrong
    end
  end

  # +line+ with another character at +at+.
  def changed(line, at)
    out = line + ""
    out.setbyte(at, out.getbyte(at) == 80 ? 81 : 80)
    out
  end

  def test_every_character_of_the_other_forms
    return assert(true) unless IshKernel.respond_to?(:kanji)

    seen = []
    182.times do |v|
      [true, false].each do |second|
        c = IshKernel.kanji(v, second)
        assert_equal v, IshKernel.kanji_value(c, second)
        seen << c unless second
      end
    end
    # no control, no space, and none twice
    assert_equal [182, 39, 233], [seen.uniq.size, seen.min, seen.max]
    128.times { |v| assert_equal v, IshKernel.eight(IshKernel::EIGHT[v]) if v != 7 }
    assert_equal 7, IshKernel.eight(63)
    256.times do |c|
      assert_equal seen.include?(c), IshKernel.kanji_value(c, false) >= 0
      assert_equal (c == 63 || (c != 46 && IshKernel::EIGHT.include?(c))), IshKernel.eight(c) >= 0
      # what is no second half of Shift_JIS
      assert_equal c >= 64 && c <= 248 && ![96, 127, 160].include?(c), IshKernel.kanji_value(c, true) >= 0
      assert_equal (c >= 128 && c < 160) || (c >= 224 && c <= 252), IshKernel.half?(c)
    end
  end

  def test_a_file_in_pieces
    [[:jis7, 60], [:jis8, 66], [:sjis, 70]].each do |form, line|
      [5, line * line - 2, line * line - 1, line * line + 7].each do |size|
        data = bytes(size)
        whole = Ish::Encoder.new(name: "a", form: form).encode(data)
        encoder = Ish::Encoder.new(name: "a", form: form, size: size)
        # and once more with the same encoder
        2.times do
          got = ""
          longest = 0
          at = 0
          while at < size || got == ""
            piece = encoder.encode(data.byteslice(at, 700))
            longest = piece.bytesize if piece.bytesize > longest
            got << piece
            at += 700
          end
          assert(got == whole)
          # no more than two blocks at a time
          assert(longest <= 2 * (line + 2) * 80 + 400)
        end
      end
    end
  end

  def test_pieces_that_do_not_fit
    encoder = Ish::Encoder.new(name: "a", size: 10)
    encoder.encode("12345")
    assert_raise(ArgumentError) { encoder.encode("123456") }
    assert(encoder.encode("67890") != "")
    assert_raise(ArgumentError) { Ish::Encoder.new(name: "a", size: 10).encode("a" * 11) }
    [-1, 1 << 30].each { |size| assert_raise(ArgumentError) { Ish::Encoder.new(name: "a", size: size) } }
    Ish::Encoder.new(name: "a", size: (1 << 30) - 1)
    assert_raise(ArgumentError) { Ish::Encoder.new(name: "a", form: :jis9) }
  end

  def test_first_lines_of_other_kinds_fail
    # volume, bytes of a line, form, and a size over 2**30
    [[1, 1], [6, 69], [7, 1], [11, 15], [5, 64]].each do |at, byte|
      first = IshKernel.head("a.txt", 5, 61).split("\n")[1]
      assert_equal ["", :failed], read([altered(first, at, byte)] + HELLO[3, 3])
      decoder = Ish::Decoder.new
      decoder.decode(altered(first, at, byte) + "\n")
      assert_equal [true, 0], [decoder.failed?, decoder.size]
    end
    assert_equal ["hello", :complete], read([altered(HELLO[0], 26, 1)] + HELLO[3, 1])
  end

  # +line+ with another byte at +at+ and the right check value for it.
  def altered(line, at, byte)
    raw = unwritten(line)
    raw.setbyte(at, byte)
    crc = 0xFFFF
    61.times do |i|
      crc ^= raw.getbyte(i) << 8
      8.times { crc = crc & 0x8000 == 0 ? crc << 1 : ((crc << 1) ^ 0x1021) & 0xFFFF }
    end
    raw.setbyte(61, (crc ^ 0xFFFF) >> 8)
    raw.setbyte(62, (crc ^ 0xFFFF) & 255)
    written(raw)
  end

  CHARACTERS = (33..126).map { |c| c.chr }.reject { |c| "#.`".include?(c) }

  def unwritten(line)
    bits = []
    4.times { |i| 6.times { |j| bits << (CHARACTERS.index(line[i]) >> j & 1) } }
    37.times do |i|
      v = CHARACTERS.index(line[4 + i * 2]) * 91 + CHARACTERS.index(line[5 + i * 2])
      13.times { |j| bits << (v >> j & 1) }
    end
    out = "\0" * 63
    504.times { |i| out.setbyte(i / 8, out.getbyte(i / 8) | bits[i] << (i % 8)) }
    out
  end

  def written(raw)
    bits = Array.new(505) { |i| i < 504 ? raw.getbyte(i / 8) >> (i % 8) & 1 : 0 }
    out = ""
    4.times { |i| out << CHARACTERS[number(bits, i * 6, 6)] }
    37.times do |i|
      v = number(bits, 24 + i * 13, 13)
      out << CHARACTERS[v / 91] << CHARACTERS[v % 91]
    end
    out
  end

  def number(bits, at, count)
    v = 0
    count.times { |i| v |= bits[at + i] << i }
    v
  end

  def test_line_numbers_that_no_line_has
    assert_equal ["hello", :complete], read(HELLO[0, 3] + [62, 64, 255].map { |row| altered(HELLO[3], 0, row) } + HELLO[3, 3])
  end

  def test_names_that_cannot_be_sent_raise
    ["", "a b", "a/b", "a\\b", "a:b", "a\nb", "a\0b", "x" * 201].each { |name| assert_raise(ArgumentError) { Ish::Encoder.new(name: name) } }
    assert_equal "x" * 200, name_of(lines("x", "x" * 200))
  end

  def test_a_size_of_four_bytes
    first = altered(altered(HELLO[0], 5, 1), 4, 2)
    decoder = Ish::Decoder.new
    decoder.decode(first + "\n")
    assert_equal 0x01020005, decoder.size
    # its data does not end with the first block
    assert_equal "", decoder.decode(HELLO[3] + "\n")
    assert_equal false, decoder.complete?
  end

  def test_the_file_ends_without_its_sums
    [58, 118, 3598, 3700].each do |size|
      decoder = Ish::Decoder.new
      whole = lines(bytes(size))
      data = decoder.decode(whole[0, whole.size - 2].join("\n") + "\n")
      assert(decoder.complete?)
      assert(data == bytes(size))
    end
  end

  def test_what_comes_after_the_end_does_not_matter
    decoder = Ish::Decoder.new
    decoder.decode(HELLO.join("\n") + "\n")
    assert_equal "", decoder.decode(lines("other data", "b.txt").join("\n") + "\n")
    assert_equal ["a.txt", 5, true], [decoder.name, decoder.size, decoder.complete?]
    decoder = Ish::Decoder.new
    decoder.decode(lines("x" * 100, "c.txt")[0, 5].join("\n") + "\n")
    decoder.finish
    assert_equal "", decoder.decode(HELLO.join("\n") + "\n")
    assert_equal ["c.txt", true], [decoder.name, decoder.failed?]
  end

  def test_the_end_of_a_text_without_a_file
    decoder = Ish::Decoder.new
    decoder.decode("x")
    assert_equal ["", nil], [decoder.finish, decoder.name]
    decoder.decode(HELLO[0] + "\n")
    assert_equal "a.txt", decoder.name
    assert_equal "hello", decoder.decode(HELLO.join("\n") + "\n")
  end

  def test_the_name_stays_while_the_file_comes
    decoder = Ish::Decoder.new
    decoder.decode(HELLO[0] + "\n<<< other.txt 1 byte >>>\n" + "x" * 400 + "\n")
    assert_equal ["a.txt", 5], [decoder.name, decoder.size]
    assert_equal "hello", decoder.decode(HELLO[3] + "\n")
  end

  def test_lines_that_come_twice
    data = bytes(3700)
    assert(read(lines(data).map { |line| [line, line] }.flatten) == [data, :complete])
  end

  def test_another_file_ends_a_block_that_can_be_made_up_for
    whole = lines(bytes(200))
    # without the third line of data and the last sums
    assert(read(without(whole, 6, 9) + lines("hello")) == [bytes(200), :complete])
    # no line at all
    assert_equal ["", :failed], read(whole[0, 4] + lines("hello"))
    decoder = Ish::Decoder.new
    decoder.decode((whole[0, 4] + lines("hello")[1, 1]).join("\n") + "\n")
    assert(decoder.failed?)
  end

  def test_data_of_all_ones
    assert(read(lines("\xFF" * 600)) == ["\xFF" * 600, :complete])
  end
end
