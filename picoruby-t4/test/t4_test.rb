class T4Test < Picotest::Test
  MARK = "000000000001"
  SUM = 18_481

  def dots(text)
    out = "\0" * text.bytesize
    text.bytesize.times { |i| out.setbyte(i, 1) if text.getbyte(i) == 35 }
    out
  end

  def text(bits) = bits.bytes.map { |bit| bit.to_s }.join

  def bits(text)
    out = "\0" * text.bytesize
    text.bytesize.times { |i| out.setbyte(i, text.getbyte(i) - 48) }
    out
  end

  def random(n)
    @seed = 18_000 * (@seed & 65_535) + (@seed >> 16)
    (@seed & 65_535) % n
  end

  def setup
    @seed = 362_436_069
  end

  # +count+ rows of +width+ with runs of up to +most+.
  def rows(count, width, most)
    list = []
    while list.size < count
      row = "\0" * width
      at = 0
      black = random(2)
      while at < width
        run = 1 + random(most)
        while run > 0 && at < width
          row.setbyte(at, black)
          at += 1
          run -= 1
        end
        black = 1 - black
      end
      list << row
    end
    list
  end

  def test_rows_by_hand
    encoder = T4::Encoder.new(width: 8)
    # 3 white, 2 black, 3 white
    assert_equal MARK + "1000" + "11" + "1000", text(encoder.encode(dots("...##...")))
    # a row that begins black has 0 white first
    assert_equal MARK + "00110101" + "010" + "1111", text(encoder.encode(dots("#.......")).byteslice(0, 27))
    assert_equal MARK + "00110101" + "000101", text(encoder.encode(dots("########")))
    assert_equal MARK * 6, text(encoder.finish)
    assert_equal "", encoder.encode("")
  end

  def test_long_runs
    # a multiple of 64 and the rest, which may be 0
    assert_equal MARK + "11011" + "00110101", text(T4::Encoder.new(width: 64).encode("\0" * 64))
    assert_equal MARK + "010011011" + "00110101", text(T4::Encoder.new(width: 1728).encode("\0" * 1728))
    assert_equal MARK + "00110101" + "0000001100101" + "0000110111", text(T4::Encoder.new(width: 1728).encode("\1" * 1728))
    assert_equal MARK + "000000011111" + "00110101", text(T4::Encoder.new(width: 2560).encode("\0" * 2560))
  end

  def test_every_run_of_both_colours
    # the sums over the codes of the runs of 0 to 63 and of the multiples of 64; libtiff reads and writes them
    width = 2560
    encoder = T4::Encoder.new(width: width)
    decoder = T4::Decoder.new(width: width)
    runs = (1..64).to_a + (2..39).map { |n| n * 64 } + [2559]
    sent = []
    runs.each do |run|
      sent << "\0" * run + "\1" * (width - run) << "\1" * run + "\0" * (width - run)
    end
    got = []
    sum = 7
    sent.each do |row|
      code = encoder.encode(row)
      code.bytes.each { |bit| sum = (sum * 31 + bit) % 65_521 }
      got += decoder.decode(code)
    end
    got += decoder.decode(encoder.finish)
    assert(got == sent)
    assert_equal 0, decoder.damaged
    assert_equal SUM, sum
  end

  def test_cut_anywhere
    [1, 7, 29, 64, 200].each do |width|
      sent = rows(20, width, 1 + width / 2)
      encoder = T4::Encoder.new(width: width)
      code = sent.map { |row| encoder.encode(row) }.join + encoder.finish
      assert(encoder.encode(sent.join) + encoder.finish == code)
      [1, 5, 13, 10_000].each do |size|
        decoder = T4::Decoder.new(width: width)
        got = []
        at = 0
        while at < code.bytesize
          assert_equal false, decoder.finished? if at < code.bytesize - 72
          got += decoder.decode(code.byteslice(at, size))
          at += size
        end
        assert(got == sent)
        assert_equal [0, true], [decoder.damaged, decoder.finished?]
      end
    end
  end

  def test_the_widest_rows
    width = 2560
    encoder = T4::Encoder.new(width: width)
    decoder = T4::Decoder.new(width: width)
    # as many codes as there can be, and as few
    sent = ["\0\1" * 1280, "\1\0" * 1280, "\0" * width, "\1" * width]
    got = decoder.decode(encoder.encode(sent.join) + encoder.finish)
    assert(got == sent)
    assert_equal 0, decoder.damaged
  end

  def test_noise_cut_anywhere
    width = 64
    encoder = T4::Encoder.new(width: width)
    code = encoder.encode("\0" * width + "\1" * width) + bits(MARK)
    # rows of any bits, with 0s before the marks, and good ones between
    40.times do |i|
      (5 + random(200)).times { code << (random(3) == 0 ? "\0" : "\1") }
      code << bits("0" * random(9) + MARK) << encoder.encode(rows(1, width, 70)[0]).byteslice(12, 1000) + bits(MARK) if i % 2 == 0
      code << bits("0" * 30 + "1" + "0" * random(15) + "1") if i % 5 == 0
    end
    code << encoder.finish
    whole = T4::Decoder.new(width: width)
    expected = whole.decode(code)
    assert(whole.damaged > 20)
    assert(expected.size - whole.damaged > 20)
    [1, 3, 11].each do |size|
      decoder = T4::Decoder.new(width: width)
      got = []
      at = 0
      while at < code.bytesize
        got += decoder.decode(code.byteslice(at, size))
        at += size
      end
      assert(got == expected)
      assert_equal whole.damaged, decoder.damaged
    end
  end

  def test_damage_ends_with_the_row
    width = 37
    sent = rows(30, width, 6)
    encoder = T4::Encoder.new(width: width)
    codes = sent.map { |row| encoder.encode(row) }
    hurt = codes.dup
    # a bit is turned, one is missing, and one is too many
    hurt[5] = codes[5] + ""
    hurt[5].setbyte(20, 1 - hurt[5].getbyte(20))
    hurt[11] = codes[11].byteslice(0, 20) + codes[11].byteslice(21, codes[11].bytesize)
    hurt[17] = codes[17].byteslice(0, 20) + "\1" + codes[17].byteslice(20, codes[17].bytesize)
    decoder = T4::Decoder.new(width: width)
    got = decoder.decode(hurt.join + encoder.finish)
    assert_equal 30, got.size
    others = (0...30).to_a - [5, 11, 17]
    assert(others.all? { |i| got[i] == sent[i] })
    # each is as the one before, unless what it says fits the width by chance
    assert_equal 3, decoder.damaged
    assert([5, 11, 17].all? { |i| got[i] == sent[i - 1] })
  end

  def test_a_lost_mark_takes_a_row
    encoder = T4::Encoder.new(width: 8)
    codes = ["##......", "..##....", "....##..", "......##"].map { |row| encoder.encode(dots(row)) }
    codes[2] = codes[2].byteslice(12, 100)
    decoder = T4::Decoder.new(width: 8)
    got = decoder.decode(codes.join + encoder.finish)
    assert_equal ["##......", "##......", "......##"].map { |row| dots(row) }, got
    assert_equal 1, decoder.damaged
  end

  def test_wrong_rows
    rows = {
      # too short, too long, no end, no code, a 1 after the end, a multiple of 64 without a rest
      "1000" => false, "1000" + "11" + "1000" + "11" => false, "10011" + "1" => false, "1000" + "000000001" => false,
      "10011" + "0001" => false, "1000" + "0000001111" => false, "10011" + "00000" => true, "1000" + "11" + "1000" => true
    }
    rows.each do |code, right|
      decoder = T4::Decoder.new(width: 8)
      got = decoder.decode(bits(MARK + code + MARK))
      assert_equal 1, got.size
      assert_equal right ? 0 : 1, decoder.damaged
      # there is no row before to copy
      assert_equal "\0" * 8, got[0] unless right
    end
  end

  def test_only_a_mark_begins
    encoder = T4::Encoder.new(width: 8)
    page = encoder.encode(dots("..####..")) + encoder.finish
    decoder = T4::Decoder.new(width: 8)
    assert_equal [], decoder.decode(bits("110100111011010000000000" + "101"))
    # more 0s than a mark has are fine
    assert_equal [dots("..####..")], decoder.decode(bits("0000") + page)
    assert_equal [0, true], [decoder.damaged, decoder.finished?]
  end

  def test_the_end_of_a_page
    encoder = T4::Encoder.new(width: 8)
    decoder = T4::Decoder.new(width: 8)
    row = dots("..####..")
    assert_equal false, decoder.finished?
    decoder.decode(encoder.encode(row))
    decoder.decode(bits(MARK))
    assert_equal false, decoder.finished?
    # one mark after a mark may be noise, two are the end
    decoder.decode(bits(MARK))
    assert_equal false, decoder.finished?
    decoder.decode(bits(MARK))
    assert_equal true, decoder.finished?
    decoder.decode(bits(MARK * 5))
    assert_equal true, decoder.finished?
    # another page
    assert_equal [row], decoder.decode(encoder.encode(row).byteslice(12, 100) + bits(MARK))
    assert_equal false, decoder.finished?
    decoder.decode(encoder.finish)
    assert_equal [0, true], [decoder.damaged, decoder.finished?]
  end

  def test_a_mark_has_11_0s
    decoder = T4::Decoder.new(width: 8)
    assert_equal [], decoder.decode(bits(MARK + "0" * 10 + "1"))
    # that was a row of nothing right
    assert_equal ["\0" * 8], decoder.decode(bits(MARK))
    assert_equal 1, decoder.damaged
  end

  def test_settings_out_of_range
    [T4::Encoder, T4::Decoder].each do |owner|
      [0, 2561].each { |width| assert_raise(ArgumentError) { owner.new(width: width) } }
      [1, 2560].each { |width| assert(owner.new(width: width)) }
    end
    assert_raise(ArgumentError) { T4::Encoder.new(width: 8).encode("\0" * 9) }
  end
end
