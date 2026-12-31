class QRTest < Picotest::Test
  # "noroshi" in version 1 with medium correction and mask 0, as qrencode 4.1.1 writes it.
  NOROSHI = %w[
    #######.....#.#######
    #.....#.#...#.#.....#
    #.###.#..#..#.#.###.#
    #.###.#..#....#.###.#
    #.###.#.#...#.#.###.#
    #.....#..##.#.#.....#
    #######.#.#.#.#######
    .........####........
    #.#.#.#..###....#..#.
    ..#.#...#.....##..###
    #....##..#..#...##.##
    ..##.#...#....#....##
    #.###.###.#.#.#..#.#.
    ........#..#.#.###.##
    #######...##.####..##
    #.....#....###.#....#
    #.###.#.#..#.##....##
    #.###.#..#....###.##.
    #.###.#.##..#..###..#
    #.....#...#...#.#..#.
    #######.#.#.#.#.##.##
  ].freeze

  # For the versions 1 to 10 at each level, full of the letter n and with the mask version % 8, a sum
  # over the square. The squares were the same as those of qrencode.
  SUMS = [
    [44_564, 33_956, 13_283, 53_261], [55_537, 54_467, 65_461, 6571], [49_920, 24_550, 64_282, 61_194],
    [53_520, 11_363, 18_515, 38_650], [30_620, 5746, 59_167, 15_981], [24_759, 46_585, 17_614, 64_697],
    [54_466, 8108, 58_210, 13_466], [60_120, 28_199, 2879, 14_974], [63_542, 62_188, 23_097, 39_089],
    [48_887, 17_371, 14_366, 13_193]
  ].freeze

  def lines(dots, side)
    Array.new(dots.bytesize / side) { |i| dots.byteslice(i * side, side).bytes.map { |dot| dot == 1 ? "#" : "." }.join }
  end

  def test_the_square_that_qrencode_writes
    assert_equal NOROSHI, lines(QRKernel.encode("noroshi", 1, 1, 0), 21)
  end

  def test_every_version_and_level
    SUMS.each_with_index do |sums, i|
      sums.each_with_index do |sum, level|
        version = i + 1
        dots = QRKernel.encode("n" * QRKernel.capacity(version, level), version, level, version % 8)
        assert_equal (17 + 4 * version) * (17 + 4 * version), dots.bytesize
        got = 7
        dots.bytes.each { |dot| got = (got * 31 + dot) % 65_521 }
        assert_equal sum, got
      end
    end
  end

  def test_every_mask
    # what differs between two masks is where one of them turns dots
    first = QRKernel.encode("noroshi", 1, 1, 0)
    8.times do |mask|
      dots = QRKernel.encode("noroshi", 1, 1, mask)
      wrong = 0
      441.times do |at|
        x = at % 21
        y = at / 21
        # only below and right of the corners all dots are data
        next if x < 9 || y < 9

        turned = first.getbyte(at) != dots.getbyte(at)
        wrong += 1 if turned != (turns(mask, x, y) != turns(0, x, y))
      end
      assert_equal 0, wrong
    end
  end

  # The masks as the standard writes them.
  def turns(mask, x, y)
    [(y + x) % 2, y % 2, x % 3, (y + x) % 3, (y / 2 + x / 3) % 2, y * x % 2 + y * x % 3, (y * x % 2 + y * x % 3) % 2,
     ((y + x) % 2 + y * x % 3) % 2][mask] == 0
  end

  # The cost of a mask as the standard counts it, line by line.
  def slow_cost(dots, side)
    rows = lines(dots, side)
    columns = Array.new(side) { |x| rows.map { |row| row.getbyte(x).chr }.join }
    sum = 0
    (rows + columns).each do |line|
      run = 0
      side.times do |i|
        run = i > 0 && line.getbyte(i) == line.getbyte(i - 1) ? run + 1 : 1
        sum += 3 if run == 5
        sum += 1 if run > 5
      end
      # the white margin counts for four dots
      wide = "...." + line + "...."
      (wide.bytesize - 10).times do |i|
        part = wide.byteslice(i, 11)
        sum += 40 if part == "#.###.#...." || part == "....#.###.#"
      end
    end
    (side - 1).times do |y|
      (side - 1).times do |x|
        four = [rows[y].getbyte(x), rows[y].getbyte(x + 1), rows[y + 1].getbyte(x), rows[y + 1].getbyte(x + 1)]
        sum += 3 if four.all? { |dot| dot == four[0] }
      end
    end
    black = dots.bytes.select { |dot| dot == 1 }.size
    # 10 for each 5% that the black is off a half, not counting the first
    steps = 0
    steps += 1 while (black * 100 - 50 * side * side).abs > (steps + 1) * 5 * side * side
    sum + steps * 10
  end

  def test_the_mask_that_costs_least_is_taken
    # two masks cost the same for n61
    [["noroshi", 1, 1], ["n61", 1, 1], ["", 1, 3], ["\0" * 20, 2, 0], ["n" * 60, 7, 3], ["\xFF" * 30, 3, 1]].each do |bytes, version, level|
      side = 17 + 4 * version
      costs = Array.new(8) do |mask|
        dots = QRKernel.encode(bytes, version, level, mask)
        cost = slow_cost(dots, side)
        assert_equal cost, QRKernel.cost(dots, side) if QRKernel.respond_to?(:cost)
        cost
      end
      least = costs.index(costs.min)
      assert(QRKernel.encode(bytes, version, level, -1) == QRKernel.encode(bytes, version, level, least))
    end
  end

  def test_the_cost_of_many_squares
    # the compiled kernel shows it in the mask only
    return assert(true) unless QRKernel.respond_to?(:cost)

    wrong = 0
    40.times do |i|
      dots = QRKernel.encode("cost #{i}", 1, i % 4, i % 8) if i % 4 < 2
      dots ||= QRKernel.encode("c#{i}", 1, i % 4, i % 8)
      wrong += 1 if QRKernel.cost(dots, 21) != slow_cost(dots, 21)
    end
    # even areas, all black but for a dot, and near a step
    ["\1" * 441, "\0" * 441, "\1" * 243 + "\0" * 198, "\1" * 242 + "\0" * 199, "\0" * 220 + "\1" * 221].each do |dots|
      wrong += 1 if QRKernel.cost(dots, 21) != slow_cost(dots, 21)
    end
    assert_equal 0, wrong
  end

  def test_a_margin
    encoder = QR::Encoder.new(version: 1, margin: 2)
    assert_equal 25, encoder.side
    rows = lines(encoder.encode("noroshi"), 25)
    assert_equal 25, rows.size
    assert_equal ["." * 25] * 2, rows[0, 2]
    assert_equal ["." * 25] * 2, rows[23, 2]
    assert_equal lines(QRKernel.encode("noroshi", 1, 1, -1), 21).map { |row| "..#{row}.." }, rows[2, 21]
    assert_equal 29, QR::Encoder.new(version: 1).side
    bare = QR::Encoder.new(version: 1, margin: 0)
    assert_equal 21, bare.side
    assert(bare.encode("noroshi") == QRKernel.encode("noroshi", 1, 1, -1))
  end

  def test_what_fits
    # from the table of the standard
    { [1, :low] => 17, [1, :medium] => 14, [1, :quartile] => 11, [1, :high] => 7, [5, :medium] => 84, [9, :high] => 98,
      [10, :low] => 271, [10, :medium] => 213, [10, :high] => 119 }.each do |(version, correction), size|
      encoder = QR::Encoder.new(version: version, correction: correction)
      assert_equal size, encoder.capacity
      assert_equal encoder.side * encoder.side, encoder.encode("a" * size).bytesize
      assert_raise(ArgumentError) { encoder.encode("a" * (size + 1)) }
    end
  end

  def test_settings_out_of_range
    [{ version: 0 }, { version: 11 }, { version: 1, margin: -1 }, { version: 1, margin: 101 }, { version: 1, correction: :best }].each do |settings|
      assert_raise(ArgumentError) { QR::Encoder.new(**settings) }
    end
    assert_equal 221, QR::Encoder.new(version: 1, margin: 100).side
    assert_equal 65, QR::Encoder.new(version: 10).side
  end

  def turn(dots, places)
    dots = dots + ""
    places.each { |at| dots.setbyte(at, 1 - dots.getbyte(at)) }
    dots
  end

  def test_what_was_encoded_is_decoded
    wrong = 0
    10.times do |i|
      4.times do |level|
        capacity = QRKernel.capacity(i + 1, level)
        [0, 1, capacity - 1, capacity].each do |size|
          bytes = Array.new(size) { |at| ((at * 73 + size * 31 + i) & 255).chr }.join
          # a mask that is given, as it takes long to find the best
          wrong += 1 if QRKernel.decode(QRKernel.encode(bytes, i + 1, level, (i + size) % 8), 21 + 4 * i) != "\1" + bytes
        end
      end
    end
    assert_equal 0, wrong
    [1, 3, 10].each { |version| assert_equal "noroshi", QR::Decoder.new.decode(QR::Encoder.new(version: version).encode("noroshi")) }
  end

  def test_every_mask_is_decoded
    8.times { |mask| assert_equal "\1noroshi", QRKernel.decode(QRKernel.encode("noroshi", 1, 1, mask), 21) }
  end

  def test_the_margin
    encoder = QR::Encoder.new(version: 2, margin: 0)
    dots = encoder.encode("noroshi")
    assert_equal "noroshi", QR::Decoder.new(margin: 0).decode(dots)
    # with a margin of 1 they are 23 dots, and no code has that many
    assert_equal nil, QR::Decoder.new(margin: 1).decode(dots)
    assert_equal nil, QR::Decoder.new.decode(dots)
    assert_equal nil, QR::Decoder.new(margin: 0).decode(QR::Encoder.new(version: 2, margin: 1).encode("noroshi"))
    assert_equal "noroshi", QR::Decoder.new(margin: 100).decode(QR::Encoder.new(version: 1, margin: 100).encode("noroshi"))
    assert_raise(ArgumentError) { QR::Decoder.new(margin: -1) }
    assert_raise(ArgumentError) { QR::Decoder.new(margin: 101) }
  end

  def test_what_is_no_code
    decoder = QR::Decoder.new(margin: 0)
    ["", "\0", "\0" * 440, "\0" * 442, "\0" * 17 * 17, "\0" * 441, "\1" * 441, "\0" * 22 * 22, "\0" * 61 * 61].each do |dots|
      assert_equal nil, decoder.decode(dots)
    end
  end

  def test_the_format_is_read_with_errors
    dots = QRKernel.encode("noroshi", 1, 1, 5)
    first = [0, 1, 2, 3, 4, 5].map { |y| y * 21 + 8 } + [7 * 21 + 8, 8 * 21 + 8, 8 * 21 + 7] + [5, 4, 3, 2, 1, 0].map { |x| 8 * 21 + x }
    second = Array.new(8) { |i| 8 * 21 + 20 - i } + Array.new(7) { |i| (14 + i) * 21 + 8 }
    # each four in one place, of which some are then closer to another format
    12.times do |i|
      assert_equal "\1noroshi", QRKernel.decode(turn(dots, first[i, 4]), 21)
      assert_equal "\1noroshi", QRKernel.decode(turn(dots, second[i, 4] + first[i, 2]), 21)
    end
    assert_equal "\1noroshi", QRKernel.decode(turn(dots, first[0, 3] + second[0, 4]), 21)
    assert_equal "\1noroshi", QRKernel.decode(turn(dots, first[12, 3] + second[6, 3]), 21)
    # four too many in both
    assert_equal "", QRKernel.decode(turn(dots, [first[0], first[4], first[7], first[11], second[0], second[4], second[7], second[11]]), 21)
  end

  # The places of the 8 dots of the byte +n+ of what version 1 holds, for the first 12: the columns at
  # the right, up and down.
  def byte_places(n)
    column = 19 - n / 3 * 2
    row = n / 3 & 1 == 0 ? 20 - n % 3 * 4 : 9 + n % 3 * 4
    step = n / 3 & 1 == 0 ? -1 : 1
    Array.new(8) { |i| (row + i / 2 * step) * 21 + column + 1 - i % 2 }
  end

  def test_wrong_bytes_are_corrected_up_to_a_number
    # check bytes, and how many wrong bytes the standard lets a version 1 correct
    [[0, 2], [1, 4], [2, 6], [3, 8]].each do |level, most|
      dots = QRKernel.encode("abc", 1, level, 3)
      (most + 1).times do |count|
        places = Array.new(count) { |i| byte_places(i) }.flatten
        assert_equal "\1abc", QRKernel.decode(turn(dots, places), 21)
      end
      places = Array.new(most + 1) { |i| byte_places(i) }.flatten
      assert_equal "", QRKernel.decode(turn(dots, places), 21)
      # one wrong bit in each byte is as bad as all
      places = Array.new(most) { |i| byte_places(11 - i)[i % 8] }
      assert_equal "\1abc", QRKernel.decode(turn(dots, places), 21)
    end
  end

  def test_blocks_are_corrected_each
    # in every version and level, wrong dots all over
    wrong = 0
    10.times do |i|
      4.times do |level|
        version = i + 1
        bytes = "b" * QRKernel.capacity(version, level)
        dots = QRKernel.encode(bytes, version, level, i % 8)
        each = [240, 120, 70, 60][level]
        places = Array.new(dots.bytesize / each) { |n| n * each + each - 1 }
        wrong += 1 if QRKernel.decode(turn(dots, places), 17 + 4 * version) != "\1" + bytes
      end
    end
    assert_equal 0, wrong
  end

  # A code of version 1, low, for the bytes +data+ as they are, whatever their kind.
  def raw(data)
    bytes = QRKernel.data_of("", 1, 0)
    data.each_with_index { |byte, i| bytes.setbyte(i, byte) }
    square = "\0" * 441
    QRKernel.patterns(square, 21, 1)
    QRKernel.place(square, 21, QRKernel.blocks(bytes, 1, 0))
    QRKernel.turn(square, 21, 2)
    QRKernel.write_format(square, 21, 0, 2)
    square
  end

  def test_kinds_and_parts
    # the compiled kernel has only what the classes call
    return assert(true) unless QRKernel.respond_to?(:data_of)

    # "a", then "bc", then the end
    assert_equal "\1abc", QRKernel.decode(raw([0x40, 0x16, 0x14, 0x02, 0x62, 0x63, 0x00]), 21)
    # a number, and a part of bytes that is longer than the code
    assert_equal "", QRKernel.decode(raw([0x10, 0x04, 0x10]), 21)
    assert_equal "", QRKernel.decode(raw([0x4F, 0xF6]), 21)
    # the last four bits are a kind too
    assert_equal "", QRKernel.decode(raw([0x41, 0x16] + [0x16] * 16 + [0x11]), 21)
    assert_equal "", QRKernel.decode(raw([0x41, 0x26]), 21)
    assert_equal "\1" + "a" * 17, QRKernel.decode(raw([0x41, 0x16] + [0x16] * 16 + [0x10]), 21)
    # a second part of no bytes that ends with the code
    assert_equal "\1" + "a" * 16, QRKernel.decode(raw([0x41, 0x06] + [0x16] * 15 + [0x14, 0x00]), 21)
    # a third part whose number is cut off
    assert_equal "", QRKernel.decode(raw([0x40, 0x16, 0x14, 0x0E] + [0x61] * 14 + [0x40]), 21)
    # bits before the bytes that are not a kind
    assert_equal "\1", QRKernel.decode(raw([0x00, 0x16]), 21)
  end

  def random(n)
    @seed = 18_000 * ((@seed || 362_436_069) & 65_535) + ((@seed || 362_436_069) >> 16)
    (@seed & 65_535) % n
  end

  # A word of version 1 at +level+, with its check bytes.
  def word(level)
    QRKernel.blocks(QRKernel.data_of("w" * QRKernel.capacity(1, level), 1, level), 1, level)
  end

  def test_words_with_errors_by_chance
    return assert(true) unless QRKernel.respond_to?(:correct)

    t = QRKernel.tables
    [[0, 7, 2], [1, 10, 4], [2, 13, 6], [3, 17, 8]].each do |level, checks, most|
      right = word(level)
      wrong = 0
      false_word = 0
      150.times do |i|
        damaged = right + ""
        count = i % (most + 4)
        places = []
        while places.size < count
          # some next to each other, and some with the same error
          place = i % 3 == 0 && places.size > 0 ? (places[-1] + 1) % 26 : random(26)
          next if places.include?(place)

          places << place
          damaged.setbyte(place, damaged.getbyte(place) ^ (i % 4 == 0 ? 1 << i % 8 : 1 + random(255)))
        end
        corrected = QRKernel.correct(damaged, checks, t)
        wrong += 1 if count <= most && !(corrected && damaged == right)
        # with too many errors it is another word at most, never what is no word
        false_word += 1 if corrected && !QRKernel.right?(damaged, checks, t, Array.new(checks, 0))
      end
      assert_equal 0, wrong
      assert_equal 0, false_word
    end
  end

  def test_words_that_chance_hardly_makes
    return assert(true) unless QRKernel.respond_to?(:correct)

    t = QRKernel.tables
    # check bytes, bytes, the errors in a word of 0s, and whether it can be corrected: two that take each
    # other away in the first sum, and two with too many errors, whose places look right for a long time
    [[7, 26, { 4 => 1, 14 => 1 }, true],
     [13, 26, { 2 => 100, 3 => 53, 4 => 1, 11 => 54, 13 => 1, 15 => 1, 16 => 43 }, false],
     [18, 30, { 4 => 31, 8 => 1, 10 => 217, 16 => 1, 23 => 1, 24 => 1, 26 => 1, 27 => 1, 28 => 192, 29 => 1 }, false]].each do |checks, size, errors, good|
      word = "\0" * size
      errors.each { |place, error| word.setbyte(place, error) }
      assert_equal good, QRKernel.correct(word, checks, t)
      assert_equal "\0" * size, word if good
    end
  end

  def test_blocks_of_two_lengths
    return assert(true) unless QRKernel.respond_to?(:correct_blocks)

    # 4 blocks with 18 check bytes, of which the last 2 have 16 bytes and the others 15
    data = Array.new(62) { |i| (i * 7 & 255).chr }.join
    bytes = QRKernel.blocks(data, 5, 2)
    assert_equal data, QRKernel.correct_blocks(bytes, 5, 2)
    4.times do |block|
      damaged = bytes + ""
      # as many as can be corrected, so none may be read at a wrong place besides
      9.times { |i| damaged.setbyte(i * 4 + block, damaged.getbyte(i * 4 + block) ^ (i + 1)) }
      assert_equal data, QRKernel.correct_blocks(damaged, 5, 2)
      damaged.setbyte(40 + block, damaged.getbyte(40 + block) ^ 1)
      assert_equal "", QRKernel.correct_blocks(damaged, 5, 2)
    end
  end
end
