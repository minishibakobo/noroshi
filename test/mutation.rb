# Changes one place of a gem's Ruby at a time and runs the gem's tests on it: mutation.rb NAME...
# with picoruby-picotest-mutation, on CRuby and the PicoRuby in $RUBY. Fails if a change goes
# unnoticed that equivalent_mutants.txt does not explain. With $AGAIN, the output of a run, only the
# changes that it lists as UNEXPLAINED are made.
$LOAD_PATH.unshift(ENV.fetch("PICOTEST_MUTATION_DIR") { abort "PICOTEST_MUTATION_DIR names no picoruby-picotest-mutation" } + "/mrblib",
                   ENV.fetch("PICOTEST_PARALLEL_DIR") { abort "PICOTEST_PARALLEL_DIR names no picoruby-picotest-parallel" } + "/mrblib")
require "picotest"
require "picotest-parallel"
require "picotest-mutation"
require "tmpdir"

Dir.chdir(File.expand_path("..", __dir__))
jobs = (ENV["JOBS"] || 4).to_i
timeout = (ENV["TIMEOUT"] || 10).to_f

# "file: line => changed line" => why no test can see it
explained = File.readlines("test/equivalent_mutants.txt", chomp: true).reject { |line| line.empty? || line.start_with?("#") }
                .to_h { |line| line.split(" # ", 2) }
again = ENV["AGAIN"] && File.readlines(ENV["AGAIN"], chomp: true).filter_map { |line| line[/\AUNEXPLAINED  (.*)/, 1] }
unexplained = []
rows = []
ARGV.each do |name|
  Dir["picoruby-#{name}/mrblib/*.rb"].sort.each do |path|
    source = File.read(path)
    lines = source.lines
    describe = lambda do |mutant|
      changed = Picotest::Mutant.apply(source, mutant).lines[mutant[:line] - 1].strip
      "#{File.basename(path)}: #{lines[mutant[:line] - 1].strip} => #{changed}"
    end
    mutants = Picotest::Mutants.find(source)
    mutants = mutants.select { |mutant| again.include?(describe.(mutant)) } if again
    next if mutants.empty?

    counts = Dir.mktmpdir do |dir|
      load_files = Dir["picoruby-#{name}/mrblib/*.rb"].sort
      Picotest::Runner.new(Dir.pwd, entries: [File.expand_path("picoruby-#{name}/test/#{name}_test.rb")], tmpdir: dir,
                                    load_files: load_files)
                      .run_mutations(path, mutants, jobs: jobs, timeout: timeout)
    end
    survived = counts[:survived].map(&describe)
    known, open = survived.partition { |line| explained.key?(line) }
    unexplained += open
    rows << [File.basename(path), mutants.size, counts[:detected].size, counts[:timed_out].size, known.size, open.size]
  end
end
puts "", "| source | mutants | detected | timed out | equivalent | survived |", "|---|---|---|---|---|---|"
rows.each { |row| puts "| #{row.join(' | ')} |" }
unexplained.each { |line| puts "UNEXPLAINED  #{line}" }
exit 1 unless unexplained.empty?
