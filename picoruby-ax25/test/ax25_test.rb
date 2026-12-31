class AX25Test < Picotest::Test
  # As Dire Wolf writes N0CALL-1>NOROSI,WIDE1-1:hello, but for the C bit of the source, which is 0
  # in a command.
  SAMPLE = [0x9C, 0x9E, 0xA4, 0x9E, 0xA6, 0x92, 0xE0, 0x9C, 0x60, 0x86, 0x82, 0x98, 0x98, 0x62,
            0xAE, 0x92, 0x88, 0x8A, 0x62, 0x40, 0x63, 0x03, 0xF0, 0x68, 0x65, 0x6C, 0x6C, 0x6F].freeze

  def bytes(array)
    out = "\0" * array.size
    array.each_with_index { |byte, i| out.setbyte(i, byte) }
    out
  end

  # The sample with the byte +at+ replaced.
  def changed(at, byte)
    out = bytes(SAMPLE)
    out.setbyte(at, byte)
    out
  end

  def encoder(source = "N0CALL-1", destination = "NOROSI", path = ["WIDE1-1"])
    AX25::Encoder.new(source: source, destination: destination, path: path)
  end

  def read(bytes)
    frame = AX25::Decoder.new.decode(bytes)
    frame && [frame.source, frame.destination, frame.path, frame.info]
  end

  def test_the_bytes_of_the_sample
    assert(encoder.encode("hello") == bytes(SAMPLE))
    assert_equal ["N0CALL-1", "NOROSI", ["WIDE1-1"], "hello"], read(bytes(SAMPLE))
  end

  def test_a_frame_without_a_path
    frame = AX25::Encoder.new(source: "N0CALL", destination: "CQ").encode("")
    assert_equal 16, frame.bytesize
    assert_equal ["N0CALL", "CQ", [], ""], read(frame)
  end

  def test_all_ssids_and_the_longest_path
    path = ["A", "Z9", "0", "R3-3", "R4-9", "R5-10", "R6-14", "R7-15"]
    assert_equal ["ABCDEF-15", "XYZ019-2", path, "x"], read(encoder("ABCDEF-15", "XYZ019-2", path).encode("x"))
    1.upto(15) { |ssid| assert_equal "N0CALL-#{ssid}", read(encoder("N0CALL-#{ssid}").encode("x"))[0] }
  end

  def test_any_byte_and_up_to_256_of_them
    info = "\0" * 256
    256.times { |i| info.setbyte(i, i) }
    assert(read(encoder.encode(info))[3] == info)
    assert_raise(ArgumentError) { encoder.encode(info + "x") }
  end

  def test_what_is_no_address_raises
    ["", "ABCDEFG", "n0call", "N0CALL-", "N0CALL-0", "N0CALL-16", "N0CALL-20", "N0CALL-01", "N0CALL-1A", "N0CALL-A", "N0CALL-100",
     "N0CALL-1:", "N0CALL-1/", "N0CALL-:", "N0 CALL", "N0CALL*", "-1", "A@", "A[", "A/", "A:", "A.1", "のろし"].each do |address|
      assert_raise(ArgumentError) { encoder(address) }
      assert_raise(ArgumentError) { encoder("N0CALL", address) }
      assert_raise(ArgumentError) { encoder("N0CALL", "NOROSI", ["WIDE1-1", address]) }
    end
    encoder("N0CALL", "NOROSI", ["WIDE1-1"] * 8)
    assert_raise(ArgumentError) { encoder("N0CALL", "NOROSI", ["WIDE1-1"] * 9) }
  end

  def test_repeaters_that_have_sent_the_frame_on
    assert_equal ["WIDE1-1*"], read(changed(20, 0xE3))[2]
    # the C bits of the destination and the source mean something else, as Dire Wolf sets both
    assert_equal ["N0CALL-1", "NOROSI"], read(changed(13, 0xE2))[0, 2]
    assert_equal ["N0CALL-1", "NOROSI"], read(changed(6, 0x60))[0, 2]
  end

  def test_the_poll_bit_does_not_matter
    assert_equal "hello", read(changed(21, 0x13))[3]
  end

  def test_what_is_no_ui_frame_is_nil
    # an I and an SABM frame, and another protocol
    [[21, 0x00], [21, 0x3F], [21, 0x83], [22, 0xCF]].each { |at, byte| assert_nil read(changed(at, byte)) }
    # addresses: a small letter, a 1 at the end of a character, a space at the start and in the middle
    [[0, 0xC2], [0, 0x9D], [0, 0x40], [2, 0x40], [14, 0x40], [0, 0x80], [0, 0xB6], [0, 0x5E], [0, 0x74]].each do |at, byte|
      assert_nil read(changed(at, byte))
    end
    # one address, and no end of them
    assert_nil read(changed(6, 0xE1))
    assert_nil read(bytes([0x82, 0x40, 0x40, 0x40, 0x40, 0x40, 0x60] * 11 + [3, 0xF0]))
    assert_nil read(bytes([0x82, 0x40, 0x40, 0x40, 0x40, 0x40, 0x60] * 10 + [0x82, 0x40, 0x40, 0x40, 0x40, 0x40, 0x61, 3, 0xF0]))
  end

  def test_a_frame_cut_short_is_nil
    whole = bytes(SAMPLE)
    23.times { |size| assert_nil read(whole.byteslice(0, size)) }
    assert_equal "", read(whole.byteslice(0, 23))[3]
  end

  def test_each_character_of_an_address_is_looked_at
    # an a in place of each of the 18
    [0, 7, 14].each { |at| 6.times { |i| assert_nil read(changed(at + i, 0xC2)) } }
    # no call sign at all
    [0, 7, 14].each do |at|
      frame = bytes(SAMPLE)
      6.times { |i| frame.setbyte(at + i, 0x40) }
      assert_nil read(frame)
    end
  end

  def test_one_address_is_no_frame
    [[0x82, 0x40], [0xC2, 0x40], [0x40, 0x40]].each do |first, second|
      assert_nil read(bytes([first, second, 0x40, 0x40, 0x40, 0x40, 0x63, 3, 0xF0, 0x68]))
    end
  end

  def test_the_reserved_bits_do_not_matter
    frame = encoder("N0CALL", "NOROSI", ["R1", "R2"]).encode("x")
    frame.setbyte(20, 0x80)
    frame.setbyte(27, 0x01)
    assert_equal ["R1*", "R2"], read(frame)[2]
  end
end
