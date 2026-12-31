# The time that 512 bytes take at 100 bps through a way with wrong bits both ways, if all is sent again
# until nothing is missing and if only what is missing is, as rows of a Markdown table. Each frame has
# 16 bytes and its number. Follows lib/noroshi.rb, protocols/, links.rb and app.rb in one file, and
# takes the rows to run as an argument: PART of PARTS.
COUNT = (ENV["COUNT"] || 20).to_i
RATES = [0, 5, 10, 20, 50, 100, 200].freeze
# More rounds than this are giving up.
ROUNDS = 40

# Bits one way, and how many went.
class Way
  attr_reader :bits

  def initialize(flip, seed)
    @path = BitSim::Path.new(flip: flip, seed: seed)
    @encoder = HDLC::Encoder.new
    @decoder = HDLC::Decoder.new
    @bits = 0
  end

  def carry(frames)
    sent = frames.map { |frame| @encoder.encode(frame) }.join
    @bits += sent.bytesize
    @decoder.decode(@path.pass(sent))
  end
end

def talk(document, there, back, only_missing)
  sender = AskedAgain.new(document)
  receiver = AsksAgain.new
  next_ones = sender.all
  ROUNDS.times do |i|
    there.carry(next_ones).each { |frame| receiver.take(frame) }
    request = receiver.request
    asked = request ? back.carry([request]) : []
    next_ones = asked.map { |frame| sender.answer(frame) }.flatten
    return [receiver.bytes, i + 1] if sender.done?

    # without an answer, or if it is the way to do it, all again
    next_ones = sender.all if next_ones.empty? || !only_missing
  end
  [nil, ROUNDS]
end

part = ARGV[0].to_i
parts = ARGV[1].to_i
RATES.each_with_index do |rate, i|
  next if i % parts != part

  cells = [false, true].map do |only_missing|
    messages = Messages.new
    there = Way.new(rate, 1)
    back = Way.new(rate, 2)
    whole = 0
    rounds = 0
    COUNT.times do
      document = messages.next(512)
      got, took = talk(document, there, back, only_missing)
      raise "another document came out" if got && got != document

      whole += 1 if got
      rounds += took
    end
    "#{(there.bits + back.bits) / 100 / COUNT}秒（#{(rounds.to_f / COUNT).round(1)}回、#{whole}/#{COUNT}）"
  end
  puts "resend | #{i} | #{rate / 100.0}% | #{cells.join(' | ')} |"
end
