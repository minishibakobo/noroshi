# QR codes from their dots to a camera and back, with what the gems for it have in common.
class CameraTest < Picotest::Test
  # What the finder finds and the decoder reads of +bytes+ through a camera of +width+ by +height+.
  def through(bytes, version:, width: 240, height: 180, correction: :medium, **way)
    encoder = QR::Encoder.new(version: version, correction: correction)
    white = encoder.encode(bytes).bytes.map { |dot| dot == 1 ? "\0" : "\xFF" }.join
    seen = PictureSim::Camera.new(width: width, height: height, **way).take(white, width: encoder.side)
    decoder = QR::Decoder.new(margin: 0)
    QRImage::Finder.new(width: width, height: height).find(seen).map { |dots| decoder.decode(dots) }.compact.uniq
  end

  def test_a_good_picture
    assert_equal ["noroshi"], through("noroshi", version: 1)
    assert_equal ["n" * 200], through("n" * 200, version: 10, size: 95, width: 300, height: 300)
  end

  def test_turned_and_leaning
    [{ turn: 30, size: 70 }, { turn: 180 }, { turn: -100, size: 70 }, { tilt: 30 }, { tilt: 30, sideways: true, turn: 20, size: 70 }].each do |way|
      assert_equal ["noroshi"], through("noroshi", version: 2, **way)
    end
  end

  def test_in_bad_light
    [{ blur: 1 }, { noise: 15 }, { black: 60, white: 110 }, { shade: 40 },
     # all at once takes more places for each dot
     { width: 480, height: 360, shade: 20, noise: 10, blur: 1, tilt: 10, turn: 5 }].each do |way|
      assert_equal ["noroshi"], through("noroshi", version: 2, **way)
    end
  end

  def test_what_cannot_be_read
    [{ size: 8 }, { black: 100, white: 100 }, { blur: 12 }, { size: 200 }].each { |way| assert_equal [], through("noroshi", version: 2, **way) }
  end
end
