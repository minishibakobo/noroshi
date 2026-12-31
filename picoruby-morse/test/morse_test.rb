class MorseTest < Picotest::Test
  # ITU-R M.1677-1
  CODES = {
    "A" => ".-", "B" => "-...", "C" => "-.-.", "D" => "-..", "E" => ".", "F" => "..-.", "G" => "--.", "H" => "....",
    "I" => "..", "J" => ".---", "K" => "-.-", "L" => ".-..", "M" => "--", "N" => "-.", "O" => "---", "P" => ".--.",
    "Q" => "--.-", "R" => ".-.", "S" => "...", "T" => "-", "U" => "..-", "V" => "...-", "W" => ".--", "X" => "-..-",
    "Y" => "-.--", "Z" => "--..",
    "1" => ".----", "2" => "..---", "3" => "...--", "4" => "....-", "5" => ".....", "6" => "-....", "7" => "--...",
    "8" => "---..", "9" => "----.", "0" => "-----",
    "." => ".-.-.-", "," => "--..--", ":" => "---...", "?" => "..--..", "'" => ".----.", "-" => "-....-",
    "/" => "-..-.", "(" => "-.--.", ")" => "-.--.-", "\"" => ".-..-.", "=" => "-...-", "+" => ".-.-.", "@" => ".--.-."
  }

  ALL = "ABCDEFGHIJKLMNOPQRSTUVWXYZ 0123456789 .,:?'-/()\"=+@"

  # +times+, in dots of 100 ms, as a String of blinks.
  def blinks(*times)
    out = "\0" * (times.size * 4)
    times.each_with_index { |time, i| 4.times { |j| out.setbyte(i * 4 + j, ((time * 100_000).to_i >> (8 * j)) & 255) } }
    out
  end

  # The light of +code+, its dots and dashes, and +gap+ dots of darkness.
  def light(code, gap = 7)
    times = []
    code.each_char { |c| times << (c == "." ? 1 : 3) << -1 }
    times[-1] = -gap
    blinks(*times)
  end

  def setup
    # a dot of 100 ms
    @encoder = Morse::Encoder.new(wpm: 12)
    @decoder = Morse::Decoder.new(wpm: 12)
  end

  def test_the_light_of_sos_is_the_sample
    sample = blinks(1, -1, 1, -1, 1, -3, 3, -1, 3, -1, 3, -3, 1, -1, 1, -1, 1, -7)
    assert(@encoder.encode("SOS") == sample)
    assert_equal "SOS", @decoder.decode(sample)
  end

  def test_the_word_paris_is_50_dots
    light = @encoder.encode("PARIS")
    total = 0
    (light.bytesize / 4).times do |i|
      time = light.getbyte(i * 4) + (light.getbyte(i * 4 + 1) << 8) + (light.getbyte(i * 4 + 2) << 16)
      total += light.getbyte(i * 4 + 3) > 127 ? 16777216 - time : time
    end
    assert_equal 5_000_000, total
  end

  def test_the_code_of_each_character
    CODES.each do |character, code|
      assert(@encoder.encode(character) == light(code))
      assert_equal character, Morse::Decoder.new(wpm: 12).decode(light(code))
    end
  end

  def test_all_characters_at_every_speed_come_back
    [1, 7, 20, 100].each do |wpm|
      assert_equal ALL, Morse::Decoder.new(wpm: wpm).decode(Morse::Encoder.new(wpm: wpm).encode(ALL))
    end
  end

  def test_small_letters_are_sent_as_capitals
    assert_equal "HELLO WORLD", @decoder.decode(@encoder.encode("hello world"))
  end

  def test_spaces_in_a_row_are_one_and_those_around_the_text_none
    assert(@encoder.encode("  A   B ") == @encoder.encode("A B"))
    assert_equal "", @encoder.encode("")
    assert_equal "", @encoder.encode("  ")
  end

  def test_texts_sent_one_after_another_have_a_space_between
    assert_equal "ONE", @decoder.decode(@encoder.encode("ONE"))
    assert_equal " TWO", @decoder.decode(@encoder.encode("TWO"))
  end

  def test_blinks_cut_anywhere_give_the_same_text
    light = @encoder.encode(ALL)
    [1, 2, 3, 4, 5, 7, 333].each do |size|
      decoder = Morse::Decoder.new(wpm: 12)
      got = ""
      at = 0
      while at < light.bytesize
        got << decoder.decode(light.byteslice(at, size)) << decoder.decode("")
        at += size
      end
      assert_equal ALL, got
    end
  end

  def test_times_of_one_level_in_a_row_are_one_time
    assert_equal "N", @decoder.decode(blinks(1, 1, 1, -0.5, -0.5, 0.5, 0.5, -1, -1, -1))
  end

  def test_a_character_comes_when_the_darkness_after_it_is_2_dots
    assert_equal "", @decoder.decode(blinks(1, -1.9))
    assert_equal "E", @decoder.decode(blinks(-0.1))
  end

  def test_the_darkness_before_the_first_character_is_no_space
    assert_equal "E", @decoder.decode(blinks(-10_000, -10_000, 1, -10_000, -10_000))
    assert_equal " E", @decoder.decode(blinks(1, -3))
  end

  def test_a_sender_from_7_10_to_13_10_of_the_speed
    [7, 13].each do |wpm|
      assert_equal ALL, Morse::Decoder.new(wpm: 10).decode(Morse::Encoder.new(wpm: wpm).encode(ALL))
    end
  end

  def test_changes_shorter_than_half_a_dot_are_none
    assert_equal "NE", @decoder.decode(blinks(1.5, -0.4, 1.1, -0.5, 0.1, -0.4, 1, -1.5, 0.3, -1.2, 1, -7))
  end

  def test_what_no_character_has_is_a_star
    assert_equal "*", @decoder.decode(light("......"))
    assert_equal " *", @decoder.decode(light("." * 40))
    # light of 5 dots is no dash
    assert_equal " *", @decoder.decode(blinks(1, -1, 5, -7))
    assert_equal " E", @decoder.decode(light("."))
  end

  def test_light_that_stays_on_is_one_star
    assert_equal "*", @decoder.decode(blinks(10_000, 10_000, 10_000, -7))
    assert_equal " E", @decoder.decode(light("."))
  end

  def test_characters_without_a_code_raise
    ["A*B", "!", "%", "[", "_", "a\nb", "\0", "糸電話"].each do |text|
      assert_raise(ArgumentError) { @encoder.encode(text) }
    end
    message = begin
      @encoder.encode("SOS 糸")
    rescue ArgumentError => e
      e.message
    end
    assert_equal "no Morse code for 糸", message
  end

  def test_settings_that_cannot_work_raise
    [0, 101].each do |wpm|
      assert_raise(ArgumentError) { Morse::Encoder.new(wpm: wpm) }
      assert_raise(ArgumentError) { Morse::Decoder.new(wpm: wpm) }
    end
  end

  def test_every_byte_without_a_code_raises_by_name
    coded = CODES.keys.join + CODES.keys.join.downcase + " "
    128.times do |byte|
      text = "\0" * 1
      text.setbyte(0, byte)
      message = begin
        @encoder.encode(text)
        nil
      rescue ArgumentError => e
        e.message
      end
      assert_equal coded.include?(text) ? nil : "no Morse code for #{text}", message
    end
  end

  def test_small_letters_have_the_codes_of_capitals
    "ABCDEFGHIJKLMNOPQRSTUVWXYZ".each_char { |letter| assert(@encoder.encode(letter.downcase) == light(CODES[letter])) }
  end

  # +times+ in microseconds as a String of blinks.
  def microseconds(*times)
    out = "\0" * (times.size * 4)
    times.each_with_index { |time, i| 4.times { |j| out.setbyte(i * 4 + j, (time >> (8 * j)) & 255) } }
    out
  end

  def test_the_lines_to_the_microsecond
    # a dash from 2 dots of light on
    assert_equal "E T", @decoder.decode(microseconds(199_999, -500_000, 200_000, -200_000))
    # the end of a character from 2 dots of darkness on, a space from 5 on
    decoder = Morse::Decoder.new(wpm: 12)
    assert_equal "", decoder.decode(microseconds(100_000, -199_999))
    assert_equal "E", decoder.decode(microseconds(-1))
    assert_equal "", decoder.decode(microseconds(-299_999))
    assert_equal "E", decoder.decode(microseconds(100_000, -200_000))
    assert_equal " E", decoder.decode(microseconds(-300_000, 100_000, -200_000))
    # no signal from 5 dots of light on
    assert_equal "T*", Morse::Decoder.new(wpm: 12).decode(microseconds(499_999, -300_000, 500_000, -300_000))
    # a change from half a dot on
    assert_equal "E", Morse::Decoder.new(wpm: 12).decode(microseconds(49_999, -300_000, 50_000, -300_000))
  end

  def test_a_dot_of_no_whole_microseconds
    # 1200000 / 11 is 109090.9
    assert(Morse::Encoder.new(wpm: 11).encode("E") == microseconds(109_090, -763_630))
    assert_equal "T", Morse::Decoder.new(wpm: 11).decode(microseconds(218_180, -218_180))
  end

  def test_the_microseconds_of_blinks_cut_anywhere
    light = microseconds(200_000, -50_000, 199_999, -50_000, 200_000, -200_000, 49_999, -300_000, 50_000, -200_000)
    [1, 2, 3, 5].each do |size|
      decoder = Morse::Decoder.new(wpm: 12)
      got = ""
      at = 0
      while at < light.bytesize
        got << decoder.decode(light.byteslice(at, size))
        at += size
      end
      assert_equal "K E", got
    end
  end

  def test_a_time_in_many_pieces
    # E, 5 dots of darkness, E, each dot in pieces of its own
    got = ""
    ([blinks(0.3), blinks(0.3), blinks(0.4)] + Array.new(5) { blinks(-1) } + [blinks(0.4), blinks(0.6), blinks(-2)]).each do |piece|
      got << @decoder.decode(piece)
    end
    assert_equal "E E", got
  end

  def test_short_changes_are_forgotten
    # two of 0.3 dots with darkness between them are no light, with nothing between them they are
    assert_equal "", @decoder.decode(blinks(0.3, -1, 0.3, -3))
    assert_equal "E", @decoder.decode(blinks(0.3, 0, 0.3, -3))
    # a microsecond counts
    assert_equal " E", @decoder.decode(blinks(-2) + microseconds(49_999, 1, -300_000))
    # the darkness of 0.3 dots counts for the light once: 1.9 dots are a dot
    assert_equal " E", @decoder.decode(blinks(-2) + microseconds(100_000, -30_000, 69_999, -200_000))
  end

  def test_dashes_after_what_no_character_has
    assert_equal "*", @decoder.decode(light("--------"))
    assert_equal " *", @decoder.decode(blinks(5, -1, 3, -7))
    assert_equal " *", @decoder.decode(light(".......-"))
  end

  def test_the_longest_times
    assert_equal "*", @decoder.decode("\xFF\xFF\xFF\x7F" + blinks(-3))
    assert_equal "E", Morse::Decoder.new(wpm: 12).decode(blinks(1) + "\x00\x00\x00\x80")
  end
end
