# Sound: the gems joined as an application joins them, through a WAV file. Runs in the directory above this one.
class ProtocolTest < Picotest::Test
  def send(protocol, message, source = nil)
    sender = ProtocolSender.new(protocol, source: source)
    sender.sound(sender.bits(message))
  end

  # The messages in the WAV file at +path+, read 512 samples at a time.
  def receive(protocol, path)
    messages = []
    File.open(path, "rb") do |file|
      wav = WAV::Reader.new(file)
      raise "#{path} has #{wav.sample_rate} Hz" if wav.sample_rate != protocol.modem_settings[:sample_rate]

      receiver = ProtocolReceiver.new(protocol)
      while pcm = wav.read(512)
        messages += receiver.read(pcm)
      end
    end
    messages
  end

  def write(path, sample_rate, *parts)
    File.open(path, "wb") do |file|
      wav = WAV::Writer.new(file, sample_rate: sample_rate)
      parts.each { |pcm| wav.write(pcm) }
      wav.close
    end
  end

  def setup
    @path = "#{WORK}/protocol_test.wav"
    @protocol = Noroshi[:itodenwa]
  end

  def test_each_example_is_sent_as_the_waveform_of_its_file
    Noroshi.each do |protocol|
      protocol.examples.each do |message, wav, source|
        sample = File.open("protocols/#{wav}", "rb") { |file| WAV::Reader.new(file).read(1_000_000) }
        assert(send(protocol, message, source) == sample)
      end
    end
  end

  def test_hello_through_a_file
    write(@path, 8000, send(@protocol, "hello"))
    assert_equal ["hello"], receive(@protocol, @path)
  end

  def test_each_example_is_read_from_its_file
    Noroshi.each do |protocol|
      protocol.examples.each { |message, wav| assert_equal [message], receive(protocol, "protocols/#{wav}") }
    end
  end

  def test_messages_through_one_file
    messages = ["hello", "糸電話", "x" * 32]
    write(@path, 8000, *messages.map { |message| send(@protocol, message) + "\0" * 3200 })
    assert_equal messages, receive(@protocol, @path)
  end

  def test_two_minutes_of_silence_and_two_of_noise_hold_no_message
    write(@path, 8000, *Array.new(120, "\0" * 16000))
    assert_equal [], receive(@protocol, @path)
    air = SoundSim::Path.new(sample_rate: 8000, noise: 3000)
    write(@path, 8000, *Array.new(120) { air.pass("\0" * 16000) })
    assert_equal [], receive(@protocol, @path)
  end

  def test_a_protocol_for_amateur_radio_has_open_stages_only
    message = begin
      Noroshi.amateur_radio(:hidden) { cipher :aes, key: "secret" }
      nil
    rescue ArgumentError => e
      e.message
    end
    assert_equal "cipher is no stage of a protocol for amateur radio", message
    assert_raise(ArgumentError) { Noroshi[:hidden] }
    assert_equal [:ax25, :hdlc, :nrzi, :fsk],
                 [:packet_kind, :frame_kind, :line_kind, :modem_kind].map { |stage| Noroshi[:packet1200].send(stage) }
  end
end
