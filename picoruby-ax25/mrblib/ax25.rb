module AX25
  # What a frame holds. An address is a call sign with an SSID of 1 to 15 after a -, or without one
  # for 0. A repeater of the path that has sent the frame on ends with a *.
  class Frame
    attr_reader :source, :destination, :path, :info

    def initialize(source, destination, path, info)
      @source = source
      @destination = destination
      @path = path
      @info = info
    end
  end

  class Encoder
    # Frames go from +source+ to +destination+, through up to 8 repeaters of +path+.
    def initialize(source:, destination:, path: [])
      raise ArgumentError, "path has more than 8 repeaters" if path.size > 8

      addresses = [destination, source] + path
      addresses.each { |address| raise ArgumentError, "#{address} is no address" unless AX25Kernel.address?(address) }
      @addresses = addresses.join(" ")
    end

    # The UI frame that holds +info+, up to 256 bytes, without flags and check value.
    def encode(info)
      raise ArgumentError, "info has more than 256 bytes" if info.bytesize > 256

      AX25Kernel.encode(@addresses, info)
    end
  end

  class Decoder
    # The Frame that +bytes+ are, or nil if they are no UI frame.
    def decode(bytes)
      header = AX25Kernel.header(bytes)
      return nil if header == ""

      addresses = header.split(" ")
      Frame.new(addresses[1], addresses[0], addresses[2, 8], AX25Kernel.info(bytes))
    end
  end
end
