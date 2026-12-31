# A QR code sent as a picture through sound. others.rb has zbarimg read one, and fax.rb counts how bad
# the way may get.
class PictureTest < Picotest::Test
  def test_a_code_through_the_string_telephone
    protocol = Noroshi[:itodenwa_fax]
    dots = QR::Encoder.new(version: 3).encode("noroshi")
    width = protocol.picture_settings[:width]
    assert_equal width * width, dots.bytesize
    link = PictureLink.new(protocol, noise: 3000, echo: 10, echo_us: 52_500, ppm: 100)
    rows = link.deliver(dots)
    assert_equal 0, link.damaged
    assert_equal width * 3, rows.size
    assert(Array.new(width) { |i| rows[i * 3] }.join == dots)
    assert(Array.new(width) { |i| rows[i * 3 + 2] }.join == dots)
  end

  def test_gaps_hurt_some_rows_only
    protocol = Noroshi[:itodenwa_fax]
    dots = QR::Encoder.new(version: 3).encode("noroshi")
    link = PictureLink.new(protocol, gap_ms: 20, gap_every_ms: 3000)
    rows = link.deliver(dots)
    all = protocol.picture_settings[:width] * 3
    assert(link.damaged > 0)
    assert(link.damaged < all / 4)
    assert(rows.size > all * 9 / 10)
  end

  def test_pictures_are_not_for_amateur_radio_yet
    assert_raise(ArgumentError) { Noroshi.amateur_radio(:picture_trial) { picture :t4, width: 37 } }
  end
end
