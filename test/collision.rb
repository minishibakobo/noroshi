# Four stations on one way of sound at 100 bps: how many messages arrive if each speaks at once, waits
# for silence, or waits for silence and then by chance, as rows of a Markdown table. All sounds add
# up, and each station hears through FSK::Demodulator and HDLC::Decoder. A station does not hear while
# it speaks. Follows lib/noroshi.rb, protocols/, links.rb and app.rb in one file, and takes the rows
# to run as an argument: PART of PARTS.
MINUTES = (ENV["MINUTES"] || 20).to_i
STATIONS = 4
# Samples in a slot of 100 ms.
SLOT = 800
MANNERS = [[:at_once, nil], [:silence, 256], [:chance, 63], [:chance, 26]].freeze

class Station
  attr_reader :sent, :waited

  # +manner+ is a ListenFirst or nil.
  def initialize(manner)
    @manner = manner
    @modulator = FSK::Modulator.new(sample_rate: 8000, baud: 100, amplitude: 6000)
    @demodulator = FSK::Demodulator.new(sample_rate: 8000, baud: 100)
    @encoder = HDLC::Encoder.new
    @decoder = HDLC::Decoder.new
    @queue = []
    @sound = nil
    @sent = 0
    @waited = 0
  end

  def give(message, slot)
    @queue << [message, slot]
  end

  # What it speaks in this slot, or nil.
  def speak(slot)
    if @sound.nil? && !@queue.empty? && (@manner.nil? || @manner.go?(@demodulator.carrier?))
      message, since = @queue.shift
      @sound = @modulator.modulate(@encoder.encode(message))
      @at = 0
      @sent += 1
      @waited += slot - since
    end
    return nil unless @sound

    piece = @sound.byteslice(@at, SLOT * 2)
    @at += SLOT * 2
    @sound = nil if @at >= @sound.bytesize
    piece
  end

  def hear(pcm) = @decoder.decode(@demodulator.demodulate(pcm))
end

# Lets messages of 16 bytes come up by chance, on average one in +every+ slots at any station, and
# returns the share that the station after the sender got, the share of time that this is worth, and
# the seconds that they waited. The stations 0 and 2 do not hear each other if one is +hidden+.
def share(persist, every, hidden)
  stations = Array.new(STATIONS) { |i| Station.new(persist && ListenFirst.new(persist: persist, seed: 77 + i * 1000)) }
  random = Messages.new(every)
  want = {}
  arrived = 0
  slots = MINUTES * 600
  silence = "\0" * (SLOT * 2)
  # nothing new comes in the last minute
  (slots + 600).times do |slot|
    dice = random.next(3)
    if slot < slots && (dice.getbyte(0) * 256 + dice.getbyte(1)) % every == 0
      from = dice.getbyte(2) % STATIONS
      message = random.next(16)
      want[message] = (from + 1) % STATIONS
      stations[from].give(message, slot)
    end
    spoken = stations.map { |station| station.speak(slot) }
    voices = spoken.each_index.select { |i| spoken[i] }
    stations.each_with_index do |station, i|
      heard = voices.reject { |from| from == i || (hidden && (from - i).abs == 2 && from % 2 == 0) }
      pcm = if spoken[i] || heard.empty? then silence
            elsif heard.size == 1 && spoken[heard[0]].bytesize == SLOT * 2 then spoken[heard[0]]
            else sum(heard.map { |from| spoken[from] })
            end
      station.hear(pcm).each do |message|
        next unless want[message] == i

        want.delete(message)
        arrived += 1
      end
    end
  end
  sent = stations.map { |station| station.sent }.sum
  waited = stations.map { |station| station.waited }.sum
  [arrived * 100 / (arrived + want.size), waited / (sent * 10.0)]
end

def sum(sounds)
  out = "\0" * (SLOT * 2)
  SLOT.times do |i|
    v = 0
    sounds.each do |sound|
      next if i * 2 + 1 >= sound.bytesize

      high = sound.getbyte(i * 2 + 1)
      v += sound.getbyte(i * 2) + ((high > 127 ? high - 256 : high) << 8)
    end
    out.setbyte(i * 2, v & 255)
    out.setbyte(i * 2 + 1, (v >> 8) & 255)
  end
  out
end

# A message takes 2.1 s or so, 21 slots.
ROWS = [[200, false], [100, false], [50, false], [30, false], [100, true], [50, true]].freeze

part = ARGV[0].to_i
parts = ARGV[1].to_i
ROWS.each_with_index do |(every, hidden), i|
  next if i % parts != part

  cells = MANNERS.map do |_, persist|
    percent, waited = share(persist, every, hidden)
    "#{percent}%（#{waited.round(1)}秒）"
  end
  puts "collision | #{i} | 平均#{every / 10}秒に1通#{'、互いに聞こえない2局あり' if hidden} | #{cells.join(' | ')} |"
end
