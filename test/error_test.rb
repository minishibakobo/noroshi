# HDLC with errors in the bits. $FLIP, $DROP and $EXTRA, errors in 10000 bits, and $SEED choose
# others than those here, and the tests hold for any.
class ErrorTest < Picotest::Test
  COUNT = 300

  def setup
    chosen = ENV["FLIP"] || ENV["DROP"] || ENV["EXTRA"]
    @seed = (ENV["SEED"] || 1).to_i
    @rates = chosen ? [[ENV["FLIP"].to_i, ENV["DROP"].to_i, ENV["EXTRA"].to_i]] : [[20, 0, 0], [0, 20, 0], [0, 0, 20], [50, 20, 20]]
  end

  def link(rates, nrzi: false)
    BitLink.new(flip: rates[0], drop: rates[1], extra: rates[2], seed: @seed, nrzi: nrzi)
  end

  # The messages out of COUNT that are expected to have no error in +bits+ bits.
  def without_error(rates, bits)
    share = COUNT * 1.0
    bits.times { rates.each { |rate| share = share * (10_000 - rate) / 10_000 } }
    share
  end

  def test_as_many_messages_arrive_as_have_no_error
    [false, true].each { |nrzi| @rates.each { |rates| count(rates, nrzi) } }
  end

  def count(rates, nrzi)
    link = link(rates, nrzi: nrzi)
    messages = Messages.new
    COUNT.times { link.deliver(messages.next(16)) }
    # the message and the check value have 144 bits, and with the flags around them and the 0s put
    # in no more than 190; 45 is five times the largest standard deviation, that of a half
    assert(link.arrived >= without_error(rates, 190) - 45)
    assert(link.arrived <= without_error(rates, 144) + 45)
    assert_equal COUNT, link.arrived + link.lost
  end

  def test_the_message_after_the_errors_arrives
    @rates.each do |rates|
      path = BitSim::Path.new(flip: rates[0], drop: rates[1], extra: rates[2], seed: @seed)
      messages = Messages.new
      decoder = HDLC::Decoder.new
      missed = 0
      100.times do
        decoder.decode(path.pass(HDLC::Encoder.new.encode(messages.next(16))))
        good = messages.next(16)
        missed += 1 unless decoder.decode(HDLC::Encoder.new.encode(good)).include?(good)
      end
      assert_equal 0, missed
    end
  end

  def test_the_errors_of_a_way_are_counted
    bits = HDLC::Encoder.new.encode("hello")
    errors = BitErrors.new
    errors.add(bits, "\0\0\1" + bits + "\1\1")
    assert_equal 0, errors.wrong
    turned = bits + ""
    turned.setbyte(40, 1 - turned.getbyte(40))
    errors.add(bits, turned)
    assert_equal 1, errors.wrong
    # a bit less and one more
    errors.add(bits, bits.byteslice(0, 40) + bits.byteslice(41, 100))
    errors.add(bits, bits.byteslice(0, 40) + "\1" + bits.byteslice(40, 100))
    assert_equal 3, errors.wrong
    assert_equal (bits.bytesize - 16) * 4, errors.sent
    errors.add(bits, "")
    assert_equal 3 + bits.bytesize - 16, errors.wrong
  end

  # A way on which every message becomes another one with a right check value.
  class Forger
    def pass(_bits)
      HDLC::Encoder.new.encode("forged")
    end
  end

  def test_a_message_that_was_not_sent_is_counted
    link = BitLink.new
    link.deliver("hello")
    assert_equal [1, 0, 0], [link.arrived, link.lost, link.corrupt]
    link.instance_variable_set(:@path, Forger.new)
    link.deliver("hello")
    assert_equal [1, 1, 1], [link.arrived, link.lost, link.corrupt]
  end
end
