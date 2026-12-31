# Messages from one end to the other through a bad way. conditions.rb counts
# how bad it may get; these are the levels that have to work.
class LinkTest < Picotest::Test
  # The number of 16-byte messages out of +count+ that +link+ does not deliver.
  def lost(link, count)
    messages = Messages.new
    lost = 0
    count.times do
      message = messages.next(16)
      lost += 1 if link.deliver(message) != [message]
    end
    lost
  end

  def sound(**way) = SoundLink.new(Noroshi[:itodenwa], **way)

  def test_sound_in_noise_as_strong_as_the_signal
    # the RMS of a sine of 12000 is 8485
    assert_equal 0, lost(sound(noise: 8485), 40)
  end

  def test_sound_from_a_bad_speaker_in_a_room
    assert_equal 0, lost(sound(gain: 300, clip: 9000, lowpass: 800, echo: 20, echo_us: 52_500, noise: 1000, ppm: 100), 10)
  end

  def test_the_squelch_silences_noise
    noise = SoundSim::Path.new(sample_rate: 8000, noise: 3000).pass("\0" * 320_000)
    assert_equal 0, FSK::Demodulator.new(sample_rate: 8000, baud: 100).demodulate(noise).bytesize
    assert(FSK::Demodulator.new(sample_rate: 8000, baud: 100, squelch: 0).demodulate(noise).bytesize > 1900)
  end

  def radio(**way) = RadioLink.new(Noroshi[:packet1200], **way)

  def test_radio_with_a_weak_signal
    assert_equal 0, lost(radio(cn: 14, offset: 500), 10)
  end

  def test_radio_that_is_heard_late
    # 45 flags are 300 ms
    assert_equal 0, lost(radio(cut_ms: 250), 3)
    assert_equal 3, lost(radio(cut_ms: 250, head: 30), 3)
  end

  def test_radio_without_a_carrier_holds_no_message
    receiver = ProtocolReceiver.new(Noroshi[:packet1200])
    air = FMSim::Path.new(sample_rate: 24_000, around_ms: 5000)
    assert_equal [], receiver.read(air.pass(""))
  end

  def test_light_without_trouble
    assert_equal 0, lost(DataLight.new(baud: 100), 10)
  end

  def test_light_in_a_room
    way = { noise: 30, flicker: 200, rise: 200, fall: 500, ppm: 100, stall: 2000 }
    assert_equal 0, lost(DataLight.new(baud: 100, **way), 20)
  end

  def test_the_first_message_after_a_lamp_is_lit_in_a_dark_room
    # the lamp has 0.4 of the brightness of the LED and is lit 0.1 s before the message
    assert_equal 0, lost(DataLight.new(baud: 100, dark: 50, lamp: 400, lamp_at: 100_000), 5)
  end

  def test_a_dark_room_with_noise_shows_no_light
    clock = LightSim::Clock.new(step: 100)
    sensor = LightSim::Sensor.new("", clock: clock, noise: 10)
    blinks = Light::Reader.new(sensor, clock: clock, interval: 1000).read(60_000)
    i = 0
    on = 0
    while i < blinks.bytesize
      on += 1 if blinks.getbyte(i + 3) < 128
      i += 4
    end
    assert_equal 0, on
  end

  def test_morse_in_a_room
    way = { noise: 30, flicker: 200, rise: 200, fall: 500, ppm: 100, stall: 5000 }
    assert_equal "CQ CQ DE NOROSHI", MorseLight.new(wpm: 20, **way).deliver("CQ CQ DE NOROSHI")
  end
end
