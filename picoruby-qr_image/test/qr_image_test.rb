class QRImageTest < Picotest::Test
  # A code of version 2 for "noroshi", as picoruby-qr and qrencode write it.
  CODE = %w[
    #######.##.#...##.#######
    #.....#....####.#.#.....#
    #.###.#.#.##..###.#.###.#
    #.###.#..#....#...#.###.#
    #.###.#..#.#####..#.###.#
    #.....#.###....#..#.....#
    #######.#.#.#.#.#.#######
    ..........#.#.###........
    #.#...##.###.##....#..#.#
    ....#.....#.###..#.....##
    ##.##.#####....#....##..#
    ###.........##....#..#.##
    .##..##.#.#.##.##..###...
    .#.#.#.#....#...#..####.#
    #########...###.####....#
    ..#.##..#.###.####.###..#
    ##..#.#.###..##.#####....
    ........###..####...#...#
    #######.#.##...##.#.#...#
    #.....#..#...#..#...##.##
    #.###.#..#.###.#######..#
    #.###.#..#..#..#......#..
    #.###.#.#.#.#####.#######
    #.....#..#.##.#..###.#...
    #######.###..##..#.#.#..#
  ].freeze

  # The picture of +rows+ with +size+ places for each dot at (x, y) of an even ground.
  def draw(rows, size, width, height, x, y, black: 20, white: 230)
    out = white.chr * (width * height)
    rows.each_with_index do |row, j|
      size.times do |line|
        row.bytesize.times do |i|
          size.times { |k| out.setbyte((y + j * size + line) * width + x + i * size + k, black) } if row.getbyte(i) == 35
        end
      end
    end
    out
  end

  def lines(dots, side)
    Array.new(dots.bytesize / side) { |i| dots.byteslice(i * side, side).bytes.map { |dot| dot == 1 ? "#" : "." }.join }
  end

  def test_the_dots_of_a_code
    side = CODE.size
    [3, 4].each do |size|
      finder = QRImage::Finder.new(width: 140, height: 120)
      found = finder.find(draw(CODE, size, 140, 120, 15, 12))
      assert_equal 1, found.size
      assert_equal side * side, found[0].bytesize
      assert_equal CODE, lines(found[0], side)
    end
  end

  def test_each_picture_is_on_its_own
    finder = QRImage::Finder.new(width: 100, height: 100)
    picture = draw(CODE, 3, 100, 100, 12, 12)
    before = picture + ""
    assert_equal 1, finder.find(picture).size
    assert(picture == before)
    assert_equal [], finder.find("\xFF" * 10_000)
    assert_equal CODE, lines(finder.find(draw(CODE, 3, 100, 100, 15, 10, black: 100, white: 140))[0], CODE.size)
  end

  def test_two_codes
    left = draw(CODE, 3, 200, 100, 12, 12)
    right = draw(CODE, 3, 200, 100, 112, 12)
    both = "\0" * 20_000
    both.bytesize.times { |i| both.setbyte(i, left.getbyte(i) < right.getbyte(i) ? left.getbyte(i) : right.getbyte(i)) }
    found = QRImage::Finder.new(width: 200, height: 100).find(both)
    assert_equal 2, found.select { |dots| lines(dots, CODE.size) == CODE }.size
  end

  def test_a_code_upside_down
    turned = CODE.reverse.map { |row| row.reverse }
    found = QRImage::Finder.new(width: 100, height: 100).find(draw(turned, 3, 100, 100, 12, 12))
    assert_equal [CODE], found.map { |dots| lines(dots, CODE.size) }
  end

  def test_pictures_without_a_code
    finder = QRImage::Finder.new(width: 21, height: 21)
    ["\0" * 441, "\xFF" * 441, "\0\xFF" * 220 + "\0"].each { |picture| assert_equal [], finder.find(picture) }
  end

  def test_sizes
    finder = QRImage::Finder.new(width: 30, height: 40)
    ["", "\0" * 1199, "\0" * 1201].each { |picture| assert_raise(ArgumentError) { finder.find(picture) } }
    assert_equal [], finder.find("\0" * 1200)
    [[20, 30], [30, 20], [4097, 30], [30, 4097]].each do |width, height|
      assert_raise(ArgumentError) { QRImage::Finder.new(width: width, height: height) }
    end
    assert_equal [], QRImage::Finder.new(width: 21, height: 4096).find("\0" * 21 * 4096)
    assert_equal [], QRImage::Finder.new(width: 4096, height: 21).find("\0" * 21 * 4096)
    assert_raise(TypeError) { finder.find(nil) }
  end
end
