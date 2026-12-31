module QRImage
  # Finds QR codes in pictures of one size. src/qr_image.c has find and open.
  class Finder
    # A picture has +width+ times +height+ bytes, row by row: how bright each place is, 0 to 255.
    def initialize(width:, height:)
      raise ArgumentError, "width must be 21..4096" if width < 21 || width > 4096
      raise ArgumentError, "height must be 21..4096" if height < 21 || height > 4096

      open(width, height)
    end
  end
end
