# frozen_string_literal: true

require "fileutils"
require "rubygems/package"
require "tmpdir"
require "zlib"
require_relative "../script/benchmark_archive"

RSpec.describe BenchmarkArchive do
  def write_archive(path)
    Zlib::GzipWriter.open(path) do |gzip|
      Gem::Package::TarWriter.new(gzip) { |tar| yield tar }
    end
  end

  it "extracts regular files beneath the required root" do
    Dir.mktmpdir("json5-benchmark-archive") do |directory|
      archive = File.join(directory, "evidence.tar.gz")
      output = File.join(directory, "output")
      write_archive(archive) do |tar|
        tar.mkdir("benchmark-gate", 0o755)
        tar.add_file_simple("benchmark-gate/evidence.json", 0o644, 3) { |io| io.write("{}\n") }
      end

      described_class.extract!(archive, output)

      expect(File.binread(File.join(output, "benchmark-gate/evidence.json"))).to eq("{}\n")
    end
  end

  it "rejects path traversal entries" do
    Dir.mktmpdir("json5-benchmark-archive-traversal") do |directory|
      archive = File.join(directory, "evidence.tar.gz")
      write_archive(archive) do |tar|
        tar.add_file_simple("benchmark-gate/../escape", 0o644, 1) { |io| io.write("x") }
      end

      expect { described_class.extract!(archive, File.join(directory, "output")) }
        .to raise_error(BenchmarkArchive::ArchiveError, /unsafe path/)
      expect(File.exist?(File.join(directory, "escape"))).to be(false)
    end
  end

  it "rejects links and duplicate paths" do
    Dir.mktmpdir("json5-benchmark-archive-links") do |directory|
      link_archive = File.join(directory, "link.tar.gz")
      write_archive(link_archive) do |tar|
        tar.add_symlink("benchmark-gate/evidence.json", "/etc/passwd", 0o777)
      end
      expect { described_class.extract!(link_archive, File.join(directory, "link-output")) }
        .to raise_error(BenchmarkArchive::ArchiveError, /link or special file/)

      duplicate_archive = File.join(directory, "duplicate.tar.gz")
      write_archive(duplicate_archive) do |tar|
        2.times do
          tar.add_file_simple("benchmark-gate/evidence.json", 0o644, 3) { |io| io.write("{}\n") }
        end
      end
      expect { described_class.extract!(duplicate_archive, File.join(directory, "duplicate-output")) }
        .to raise_error(BenchmarkArchive::ArchiveError, /duplicate paths/)
    end
  end
end
