# Text to sound and back. sound.js has what it calls: the page, and the sound as files in memory.

# Has the read of a microphone and the write of a speaker, as WAV::Reader and WAV::Writer have them.
class PageSound
  attr_writer :inside

  def read
    PAGE.heard ? File.open("/heard", "rb") { |file| file.read } : ""
  end

  def write(pcm)
    File.open("/spoken", "wb") { |file| file.write(pcm) }
    PAGE.speak(@inside || false)
  end
end

class Station
  def initialize(sound)
    @sound = sound
    @rate = 48_000
    @baud = 100
    @tones = [1200, 2200]
    @carrier = false
    reset
    tune
  end

  def rate=(rate)
    return if rate == @rate

    @rate = rate
    tune
  end

  def baud=(baud)
    @baud = baud
    tune
  end

  # Sets the tone of a 1 and that of a 0, in Hz.
  def tones=(tones)
    @tones = tones
    tune
  end

  def reset
    @arrived = 0
    @dropped = 0
    @numbers = []
    forget
    show
  end

  # Sends +text+, up to 256 bytes.
  def send(text)
    return PAGE.problem("この音の高さでは送れません。#{@reason}") if @reason

    size = text.bytesize
    return PAGE.problem("文を入れてください") if size == 0
    return PAGE.problem("文が長すぎます（#{size}バイト。256バイトまで）") if size > 256

    bits = @encoder.encode(text)
    # silence lets the speaker wake up, and the receiver see that it ended
    quiet = "\0" * (@rate / 5 * 2)
    seconds = @sound.write(quiet + soften(@modulator.modulate(bits)) + quiet)
    PAGE.sending(seconds) if seconds > 0
  end

  # +count+ texts with their number, for the other side to tell which are missing.
  def series(count) = count.times { |i| send("試し #{i + 1}/#{count}") }

  def listen
    pcm = @sound.read
    return false if pcm == ""
    # with tones that cannot be, nothing is heard
    return true if @reason

    start = PAGE.now
    @decoder.decode(@demodulator.demodulate(pcm)).each { |text| take(text) }
    seconds = pcm.bytesize / 2.0 / @rate
    @spent = @spent * 0.9 + (PAGE.now - start) * 0.1
    @listened = @listened * 0.9 + seconds * 0.1
    PAGE.busy(@spent, @listened)
    count_dropped
    if @carrier != @demodulator.carrier?
      @carrier = !@carrier
      PAGE.carrier(@carrier)
      # noise after a frame is not the beginning of one
      forget unless @carrier
    end
    true
  end

  private

  # Why the two tones cannot be used here, or nil.
  def reason
    # above half of the sample rate there is no sound
    most = (@rate - 1) / 2
    high = @tones.max
    return "#{high} Hzは出せません。この端末では#{most} Hzまでです" if high > most
    return "#{@tones.min} Hzは低すぎます。#{@baud} bpsでは#{@baud * 2} Hzからです" if @tones.min < @baud * 2
    # closer tones are one tone to a receiver that listens for the length of a bit
    return "2つの音が近すぎます。#{@baud} bpsでは#{@baud} Hz以上離してください" if (@tones[0] - @tones[1]).abs < @baud

    nil
  end

  # Lets +pcm+ begin and end within 10 ms, as a sound that is there at once clicks.
  def soften(pcm)
    count = @rate / 100
    last = pcm.bytesize / 2 - 1
    i = 0
    while i < count && i < last - i
      [i, last - i].each do |at|
        value = pcm.getbyte(at * 2) | pcm.getbyte(at * 2 + 1) << 8
        value -= 65_536 if value > 32_767
        value = value * i / count
        pcm.setbyte(at * 2, value & 255)
        pcm.setbyte(at * 2 + 1, value >> 8 & 255)
      end
      i += 1
    end
    pcm
  end

  def tune
    @reason = reason
    PAGE.tuned(@tones[0], @tones[1], @reason || "")
    return if @reason

    settings = { sample_rate: @rate, baud: @baud, mark: @tones[0], space: @tones[1] }
    @modulator = FSK::Modulator.new(amplitude: 24_000, **settings)
    @demodulator = FSK::Demodulator.new(**settings)
    @encoder = HDLC::Encoder.new
    forget
    @spent = 0.0
    @listened = 0.0
  end

  def forget
    # the frames dropped so far still count
    @before = -@dropped
    @decoder = HDLC::Decoder.new
  end

  def count_dropped
    return if @decoder.dropped - @before == @dropped

    @dropped = @decoder.dropped - @before
    show
  end

  def take(text)
    @arrived += 1
    if text.start_with?("試し ")
      number = text.byteslice("試し ".bytesize, 9).to_i
      # a new series begins with a number that is not higher
      @numbers = [] if @numbers.last && number <= @numbers.last
      @numbers << number
    end
    PAGE.sound_arrived(text, text.bytesize)
    show
  end

  def show
    PAGE.sound_count(@arrived, @dropped, @numbers.empty? ? "" : "続けて送った10通のうち#{@numbers.size}通（#{@numbers.join('、')}）")
  end
end
