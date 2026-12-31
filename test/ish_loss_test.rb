# Every way to lose lines of a whole block of ish: 60 lines of data and 2 of sums.
class IshLossTest < Picotest::Test
  def setup
    @data = Messages.new.next(3598)
    @lines = Ish::Encoder.new(name: "a").encode(@data).split("\n")
    # the compiled kernel tries them all, and the one on the VM a few
    @step = IshKernel.respond_to?(:seal) ? 97 : 1
  end

  # How the file ends without the lines at +lost+, of the 62 of the block.
  def ends(lost)
    lines = []
    @lines.each_with_index { |line, i| lines << line unless lost.include?(i - 4) }
    decoder = Ish::Decoder.new
    data = decoder.decode(lines.join("\n") + "\n") + decoder.finish
    return :back if decoder.complete? && data == @data

    decoder.failed? && data == "" ? :failed : :wrong
  end

  def test_the_block_has_62_lines
    assert_equal 4 + 62, @lines.size
  end

  def test_any_one_and_any_two_lines_come_back
    62.times { |a| assert_equal :back, ends([a]) }
    tried = 0
    wrong = []
    62.times do |a|
      (a + 1).upto(61) do |b|
        tried += 1
        next if tried % @step != 0

        wrong << [a, b] if ends([a, b]) != :back
      end
    end
    assert_equal 1891, tried
    assert_equal [], wrong
  end

  def test_three_lines_do_not_and_it_is_known
    wrong = []
    tried = 0
    0.step(59, 4) do |a|
      (a + 1).step(60, 3) do |b|
        (b + 1).step(61, 3) do |c|
          tried += 1
          next if tried % @step != 0

          wrong << [a, b, c] if ends([a, b, c]) != :failed
        end
      end
    end
    assert(tried > 1000)
    assert_equal [], wrong
  end
end
