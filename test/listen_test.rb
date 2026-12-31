class ListenTest < Picotest::Test
  def test_never_over_a_carrier
    [1, 63, 256].each do |persist|
      manner = ListenFirst.new(persist: persist)
      assert_equal 0, Array.new(200) { manner.go?(true) }.select { |go| go }.size
    end
  end

  def test_by_chance_in_silence
    assert_equal 200, Array.new(200, ListenFirst.new(persist: 256)).select { |manner| manner.go?(false) }.size
    manner = ListenFirst.new(persist: 63, seed: 5)
    count = 0
    4000.times { count += 1 if manner.go?(false) }
    assert(count > 850)
    assert(count < 1120)
  end

  def test_two_stations_do_not_stay_in_step
    a = ListenFirst.new(seed: 1)
    b = ListenFirst.new(seed: 2)
    alone = 0
    100.times { alone += 1 if a.go?(false) != b.go?(false) }
    assert(alone > 20)
  end

  def test_settings_out_of_range
    [0, 257].each { |persist| assert_raise(ArgumentError) { ListenFirst.new(persist: persist) } }
  end
end

class AskAgainTest < Picotest::Test
  def test_what_is_missing_comes_again
    sender = AskedAgain.new("a" * 40, size: 16)
    receiver = AsksAgain.new
    assert_equal nil, receiver.request
    receiver.take(sender.all[0])
    assert_equal "\0\0\0\1\2", receiver.request
    again = sender.answer(receiver.request)
    assert(again == sender.all[1, 2])
    receiver.take(again[1])
    assert_equal "\0\0\0\1", receiver.request
    assert_equal [nil, false], [receiver.bytes, sender.done?]
    receiver.take(sender.answer(receiver.request)[0])
    assert_equal "a" * 40, receiver.bytes
    assert_equal [], sender.answer(receiver.request)
    assert(sender.done?)
  end

  def test_frames_that_are_about_something_else
    sender = AskedAgain.new("a" * 40, size: 16)
    # another message, a piece, a number that there is not, and too short
    ["\1\0\0\1", "\0\1\3abc", "\0\0\0\x09", "\0\0"].each { |frame| assert_equal [], sender.answer(frame) }
    assert_false sender.done?
    receiver = AsksAgain.new
    receiver.take("\0\0\0\1")
    assert_equal nil, receiver.request
  end
end
