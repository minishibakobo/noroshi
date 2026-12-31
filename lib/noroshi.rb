# What both sides of a link have to agree on, and samples of it. No gem reads this: it names the
# values for a test, and for a program that wants them by name.
#
#   Noroshi.protocol :itodenwa do
#     frame :hdlc, crc: :x25, head: 4, tail: 2
#     modem :fsk, sample_rate: 8000, baud: 100, mark: 1200, space: 2200
#     example "hello", wav: "hello.wav"
#   end
module Noroshi
  # The stages of a protocol that anyone can undo who knows it, from the message down to the sound.
  module OpenStages
    attr_reader :packet_kind, :packet_settings, :frame_kind, :frame_settings, :line_kind, :modem_kind, :modem_settings

    def packet(kind, **settings)
      @packet_kind = kind
      @packet_settings = settings
    end

    def frame(kind, **settings)
      @frame_kind = kind
      @frame_settings = settings
    end

    def line(kind)
      @line_kind = kind
    end

    def modem(kind, **settings)
      @modem_kind = kind
      @modem_settings = settings
    end

    # +message+ sent with this protocol, from the address +source+ if it has packets, is the file
    # +wav+ of the directory protocols/.
    def example(message, wav:, source: nil)
      examples << [message, wav, source]
    end

    def examples
      @examples ||= []
    end
  end

  class Protocol
    include OpenStages

    attr_reader :name, :picture_kind, :picture_settings, :code_kind, :code_settings, :recovery_kind, :recovery_settings

    def initialize(name)
      @name = name
    end

    # Rows of dots in the place of messages.
    def picture(kind, **settings)
      @picture_kind = kind
      @picture_settings = settings
    end

    # A code over the bits of all frames, which corrects those that change.
    def code(kind, **settings)
      @code_kind = kind
      @code_settings = settings
    end

    # Frames more than a document needs, which make up for some that are lost.
    def recovery(kind, **settings)
      @recovery_kind = kind
      @recovery_settings = settings
    end
  end

  # A protocol for amateur radio, which has the open stages only. The Radio Act of Japan forbids
  # amateurs to hide what they say, so a stage that hides the message belongs into Protocol and
  # never into OpenStages.
  class AmateurRadio
    include OpenStages

    attr_reader :name

    def initialize(name)
      @name = name
    end

    def method_missing(stage, *_settings, **_more)
      raise ArgumentError, "#{stage} is no stage of a protocol for amateur radio"
    end

    def respond_to_missing?(_stage, _private = false) = false
  end

  @protocols = {}

  def self.protocol(name, &block)
    protocol = Protocol.new(name)
    protocol.instance_eval(&block)
    @protocols[name] = protocol
  end

  # Names a protocol for amateur radio.
  def self.amateur_radio(name, &block)
    protocol = AmateurRadio.new(name)
    protocol.instance_eval(&block)
    @protocols[name] = protocol
  end

  def self.[](name)
    @protocols[name] || raise(ArgumentError, "no protocol #{name}")
  end

  def self.each(&block)
    @protocols.each_value(&block)
  end
end
