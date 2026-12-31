class PictureSimTest < Picotest::Test
  # A picture of 4 by 4 places: black at the top left, and else white.
  PICTURE = ("\0\0\xFF\xFF" * 2 + "\xFF" * 8).freeze

  def camera(**settings) = PictureSim::Camera.new(width: 40, height: 30, size: 80, **settings)

  # The rows of what +camera+ sees, "#" for black, "." for white and " " for what is around.
  def see(camera, picture = PICTURE, width = 4)
    seen = camera.take(picture, width: width)
    Array.new(30) { |row| seen.byteslice(row * 40, 40).bytes.map { |light| light < 80 ? "#" : (light > 170 ? "." : " ") }.join }
  end

  def sum(numbers) = numbers.inject(0) { |all, number| all + number }

  # The bounds of what is not around, and of what is black: left, right, top and bottom.
  def bounds(rows, marks)
    columns = []
    lines = []
    rows.each_with_index do |row, y|
      row.bytesize.times do |x|
        next unless marks.include?(row.getbyte(x).chr)

        columns << x
        lines << y
      end
    end
    [columns.min, columns.max, lines.min, lines.max]
  end

  def test_a_picture_right_before_it
    seen = camera.take(PICTURE, width: 4)
    assert_equal 1200, seen.bytesize
    assert_equal [30, 128, 220], seen.bytes.uniq.sort
    rows = see(camera)
    # 24 of 30 places
    assert_equal [8, 31, 3, 26], bounds(rows, "#.")
    assert_equal [8, 19, 3, 14], bounds(rows, "#")
    assert_equal 144, seen.bytes.select { |light| light == 30 }.size
    assert_equal 432, seen.bytes.select { |light| light == 220 }.size
  end

  def test_where_it_is
    assert_equal [8 + 5, 31 + 5, 3 - 2, 26 - 2], bounds(see(camera(x: 5, y: -2)), "#.")
    assert_equal [14, 25, 9, 20], bounds(see(camera(size: 40)), "#.")
    # larger than what it sees
    assert_equal [0, 39, 0, 29], bounds(see(camera(size: 200)), "#.")
  end

  def test_turned
    assert_equal [20, 31, 3, 14], bounds(see(camera(turn: 90)), "#")
    assert_equal [20, 31, 15, 26], bounds(see(camera(turn: 180)), "#")
    assert_equal [8, 19, 15, 26], bounds(see(camera(turn: -90)), "#")
    # by half of a right angle, its corners are out
    left, right, top, bottom = bounds(see(camera(turn: 45, size: 60)), "#.")
    assert((7..8).include?(left))
    assert((31..32).include?(right))
    assert((2..3).include?(top))
    assert((26..27).include?(bottom))
  end

  def test_leaning
    white = "\xFF" * 16
    rows = see(camera(tilt: 40, size: 60), white)
    left, right, top, bottom = bounds(rows, ".")
    far = rows[top].count(".")
    near = rows[bottom].count(".")
    assert(far * 100 / near >= 55)
    assert(far * 100 / near <= 70)
    # the middle of both is in the middle
    assert_equal rows[top].index("."), 40 - rows[top].rindex(".") - 1
    rows = see(camera(tilt: 40, size: 60, sideways: true), white)
    left, right, = bounds(rows, ".")
    near = rows.select { |row| row[left] == "." }.size
    far = rows.select { |row| row[right] == "." }.size
    assert(far * 100 / near >= 55)
    assert(far * 100 / near <= 70)
  end

  def test_a_wide_picture
    rows = see(camera, "\0" * 8, 4)
    assert_equal [8, 31, 9, 20], bounds(rows, "#")
    rows = see(camera, "\0" * 8, 2)
    assert_equal [14, 25, 3, 26], bounds(rows, "#")
  end

  def test_light
    seen = camera(black: 50, white: 90, around: 7).take("\0\x80\xFF\xFF", width: 2)
    assert_equal [7, 50, 70, 90], seen.bytes.uniq.sort
    seen = camera(shade: 50, black: 200, white: 200, around: 200).take("\0", width: 1)
    assert_equal 100, seen.getbyte(0)
    assert_equal 200, seen.getbyte(39)
    assert_equal 100, seen.getbyte(40)
    assert_equal seen.bytes[0, 40].sort, seen.bytes[0, 40]
  end

  def test_blur
    sharp = camera(black: 0, white: 210, around: 0).take(PICTURE, width: 4)
    seen = camera(black: 0, white: 210, around: 0, blur: 1).take(PICTURE, width: 4)
    # the average of the nine places around each that is not at the edge
    wrong = 0
    (1..28).each do |y|
      (1..38).each do |x|
        # first along the row, then along the column
        columns = [-1, 0, 1].map { |j| [-1, 0, 1].inject(0) { |all, i| all + sharp.getbyte((y + j) * 40 + x + i) } / 3 }
        wrong += 1 if seen.getbyte(y * 40 + x) != sum(columns) / 3
      end
    end
    assert_equal 0, wrong
    # an even picture stays as it is, also at the edges
    assert_equal ["\x32"], camera(black: 50, around: 50, size: 400, blur: 50).take("\0", width: 1).chars.uniq
    # the edge goes on outside: one row before a picture that is four times as large as the row is high
    seen = PictureSim::Camera.new(width: 4, height: 1, size: 400, black: 0, white: 210, blur: 1).take("\0\0\xFF\xFF", width: 4)
    assert_equal [0, 70, 140, 210], seen.bytes
  end

  def test_noise
    lights = camera(black: 100, white: 100, around: 100, noise: 10).take("\0", width: 1).bytes
    mean = sum(lights) / lights.size
    assert((98..101).include?(mean))
    square = sum(lights.map { |light| (light - 100) * (light - 100) }) / lights.size
    assert((85..115).include?(square))
    # never beyond black and white
    lights = camera(black: 0, white: 255, around: 0, noise: 100).take(PICTURE, width: 4).bytes
    assert_equal [0, 255], [lights.min, lights.max]
  end

  def test_the_same_seed_is_the_same_noise
    first = camera(noise: 20, seed: 5)
    again = camera(noise: 20, seed: 5)
    seen = first.take(PICTURE, width: 4)
    assert(seen == again.take(PICTURE, width: 4))
    assert(seen != first.take(PICTURE, width: 4))
    assert(seen != camera(noise: 20, seed: 6).take(PICTURE, width: 4))
  end

  def test_settings_out_of_range
    [{ width: 0 }, { height: 4097 }, { size: 0 }, { size: 401 }, { turn: 361 }, { turn: -361 }, { tilt: 81 }, { tilt: -1 }, { x: 4097 }, { y: -4097 },
     { blur: 51 }, { black: 256 }, { white: -1 }, { around: 256 }, { shade: 101 }, { noise: 256 }, { seed: 0 }, { seed: 1_000_000_001 }].each do |settings|
      assert_raise(ArgumentError) { PictureSim::Camera.new(**{ width: 10, height: 10 }.merge(settings)) }
    end
    # the most of all does not overflow
    camera = PictureSim::Camera.new(width: 4096, height: 1, size: 1, turn: 360, tilt: 80, x: 4096, y: -4096, blur: 1, seed: 1_000_000_000)
    assert_equal 4096, camera.take("\0", width: 1).bytesize
    camera = PictureSim::Camera.new(width: 30, height: 30, size: 400, turn: -360, tilt: 80, noise: 1)
    assert_equal 900, camera.take(PICTURE, width: 4).bytesize
  end

  # A sum over +seen+ that a change of any place changes.
  def mark(seen)
    got = 7
    seen.bytes.each { |light| got = (got * 31 + light) % 65_521 }
    got
  end

  def test_what_it_sees_does_not_change
    picture = Array.new(35) { |i| (i * 37 & 255).chr }.join
    [[33112, { noise: 7 }],
     [57161, { noise: 1, seed: 9 }],
     [24877, { turn: 37, size: 90 }],
     [10613, { turn: 217, tilt: 33, x: 3, y: -4 }],
     [56646, { turn: -90, tilt: 80, size: 150 }],
     [2544, { tilt: 80, size: 400, sideways: true }],
     [34818, { blur: 2, shade: 1 }],
     [42182, { blur: 20, shade: 77 }],
     [22160, { noise: 90, black: 0, white: 255 }],
     [26143, { width: 29, height: 37, turn: 180 }],
     [51353, { width: 2, height: 40, shade: 50 }],
     [2115, { width: 1, height: 9, shade: 50, blur: 3 }],
     [30914, { width: 5, height: 5, size: 1 }],
     [63910, { turn: -50, size: 90 }],
     [37091, { size: 250, blur: 2 }],
     [18986, { size: 250, blur: 30, turn: 20 }]].each do |expected, settings|
      seen = PictureSim::Camera.new(**{ width: 37, height: 29 }.merge(settings)).take(picture, width: 7)
      assert_equal expected, mark(seen)
    end
  end

  def test_what_is_not_set
    all = { size: 80, turn: 0, tilt: 0, sideways: false, x: 0, y: 0, blur: 0, black: 30, white: 220, around: 128, shade: 0, seed: 1 }
    bare = PictureSim::Camera.new(width: 40, height: 30, noise: 9).take(PICTURE, width: 4)
    assert(bare == PictureSim::Camera.new(width: 40, height: 30, noise: 9, **all).take(PICTURE, width: 4))
  end

  def test_the_most_of_each_setting
    [{ width: 1 }, { height: 1 }, { width: 4096 }, { height: 4096 }, { size: 1 }, { size: 400 }, { turn: 360 }, { turn: -360 }, { tilt: 80 },
     { x: 4096 }, { x: -4096 }, { y: 4096 }, { y: -4096 }, { blur: 50 }, { black: 0 }, { black: 255 }, { white: 0 }, { white: 255 },
     { around: 0 }, { around: 255 }, { shade: 100 }, { noise: 255 }, { seed: 1_000_000_000 }].each do |settings|
      size = { width: 2, height: 2 }.merge(settings)
      assert_equal size[:width] * size[:height], PictureSim::Camera.new(**size).take("\0", width: 1).bytesize
    end
    [{ width: 4097 }, { height: 0 }, { x: -4097 }, { y: 4097 }, { black: -1 }, { white: 256 }, { around: -1 }, { shade: -1 }, { noise: -1 },
     { blur: -1 }].each do |settings|
      assert_raise(ArgumentError) { PictureSim::Camera.new(**{ width: 2, height: 2 }.merge(settings)) }
    end
  end
end
