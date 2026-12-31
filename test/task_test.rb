# Kernels that share a runtime are used in turns by the Tasks of one VM.
class TaskTest < Picotest::Test
  # What each Task does, in steps with others between them. A block that C calls, such as that of
  # Array.new, cannot be left for another Task.
  def works
    random = "\0" * 600
    seed = 7
    600.times { |i| random.setbyte(i, (seed = (seed * 1103 + 12_345) % 65_536) & 255) }
    {
      sound: lambda do |turn|
        bits = HDLC::Encoder.new.encode("sound")
        pcm = FSK::Modulator.new(sample_rate: 8000, baud: 100).modulate(bits)
        demodulator = FSK::Demodulator.new(sample_rate: 8000, baud: 100)
        frames = HDLC::Decoder.new
        got = []
        in_pieces(pcm, 1000) do |piece|
          got += frames.decode(demodulator.demodulate(piece))
          turn.call
        end
        got
      end,
      text: lambda do |turn|
        text = Ish::Encoder.new(name: "a.bin").encode(random)
        decoder = Ish::Decoder.new
        got = ""
        in_pieces(text, 60) do |piece|
          got << decoder.decode(piece)
          turn.call
        end
        [got << decoder.finish, decoder.complete?]
      end,
      code: lambda do |turn|
        bits = HDLC::Encoder.new.encode("code")
        decoder = ConvolutionalCode::Decoder.new
        got = ""
        in_pieces(ConvolutionalCode::Encoder.new.encode(bits), 20) do |piece|
          got << decoder.decode(piece)
          turn.call
        end
        got << decoder.finish
        [got, got.start_with?(bits)]
      end,
      words: lambda do |turn|
        encoder = ReedSolomon::Encoder.new(data: 8, check: 4)
        decoder = ReedSolomon::Decoder.new(data: 8, check: 4)
        list = []
        while list.size < 20
          i = list.size
          word = encoder.encode(random.byteslice(i * 8, 8))
          turn.call
          word.setbyte(i % 12, word.getbyte(i % 12) ^ 85)
          got = decoder.decode(word)
          turn.call
          list << got
        end
        list
      end,
      errors: lambda do |turn|
        list = []
        while list.size < 20
          turn.call
          begin
            # a state that is none makes the kernel itself raise
            IshKernel.phase("")
            list << :none
          rescue StandardError
            list << :raised
          end
        end
        list
      end
    }
  end

  def in_pieces(string, size)
    at = 0
    while at < string.bytesize
      yield string.byteslice(at, size)
      at += size
    end
  end

  def test_tasks_that_take_turns_get_what_each_gets_alone
    alone = {}
    works.each { |name, work| alone[name] = work.call(-> {}) }
    assert_equal ["sound"], alone[:sound]
    assert_equal true, alone[:text][1]
    assert_equal true, alone[:code][1]
    assert_equal [:raised] * 20, alone[:errors]

    order = []
    tasks = {}
    works.each do |name, work|
      turn = lambda do
        order << name
        Task.pass
      end
      tasks[name] = Task.new(name: name.to_s) { work.call(turn) }
    end
    together = {}
    tasks.each do |name, task|
      task.join
      together[name] = task.value
    end
    alone.each { |name, result| assert(together[name] == result) }
    # they did take turns
    changes = 0
    (order.size - 1).times { |i| changes += 1 if order[i] != order[i + 1] }
    assert(changes > 40)
  end
end
