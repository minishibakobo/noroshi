# How many of $COUNT messages of 16 bytes arrive, are lost, and arrive as something else when bits
# are wrong, missing or extra, as rows of a Markdown table. $FLIP, $DROP and $EXTRA, errors in 10000
# bits, make one row without and one with NRZI, and one with HDLC::Decoder putting one wrong bit right; without them there is a row for each of some rates. $SEED chooses the random
# numbers. Follows links.rb in one file, and takes the rows to run as an argument: PART of PARTS.
count = (ENV["COUNT"] || 2000).to_i
seed = (ENV["SEED"] || 1).to_i
rows = []
if ENV["FLIP"] || ENV["DROP"] || ENV["EXTRA"]
  rows << { flip: ENV["FLIP"].to_i, drop: ENV["DROP"].to_i, extra: ENV["EXTRA"].to_i }
  rows << rows[0].merge(nrzi: true)
  rows << rows[0].merge(repair: true)
else
  [0, 1, 5, 10, 20, 50, 100, 200, 500, 1000].each do |rate|
    [:flip, :drop, :extra].each { |kind| rows << { kind => rate } if rate > 0 || kind == :flip }
    rows << { flip: rate, nrzi: true }
    rows << { flip: rate, repair: true }
  end
end

part = ARGV[0].to_i
parts = ARGV[1].to_i
rows.each_with_index do |errors, i|
  next if i % parts != part

  nrzi = errors.delete(:nrzi) || false
  repair = errors.delete(:repair) || false
  link = BitLink.new(**errors, seed: seed, nrzi: nrzi, repair: repair)
  messages = Messages.new
  count.times { link.deliver(messages.next(16)) }
  puts "#{nrzi ? 'nrzi' : (repair ? 'repair' : 'errors')} | #{i} | #{errors[:flip].to_i} | #{errors[:drop].to_i} | #{errors[:extra].to_i} | " \
       "#{link.arrived} | #{link.lost} | #{link.corrupt} |"
end
