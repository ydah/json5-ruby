# frozen_string_literal: true

require "fileutils"
require "rubygems/package"
require "zlib"

module BenchmarkArchive
  class ArchiveError < StandardError; end

  module_function

  def extract!(archive, directory)
    total_size = 0
    names = {}
    Zlib::GzipReader.open(archive) do |gzip|
      Gem::Package::TarReader.new(gzip) do |tar|
        tar.each do |entry|
          name = entry.full_name.delete_suffix("/")
          segments = name.split("/", -1)
          raise ArchiveError, "benchmark evidence archive contains an unsafe path" if
            name.empty? || name.start_with?("/") || name.include?("\\") ||
              segments.include?("..") || segments.include?("")
          raise ArchiveError, "benchmark evidence archive has an unexpected root" unless
            segments.first == "benchmark-gate"
          raise ArchiveError, "benchmark evidence archive contains duplicate paths" if names[name]
          names[name] = true
          destination = File.join(directory, *segments)
          if entry.directory?
            FileUtils.mkdir_p(destination)
          elsif entry.file?
            total_size += entry.header.size
            raise ArchiveError, "benchmark evidence archive is too large" if total_size > 128 * 1024 * 1024
            FileUtils.mkdir_p(File.dirname(destination))
            File.binwrite(destination, entry.read)
          else
            raise ArchiveError, "benchmark evidence archive contains a link or special file"
          end
        end
      end
    end
  rescue Zlib::GzipFile::Error, Gem::Package::TarInvalidError, SystemCallError => error
    raise ArchiveError, "invalid benchmark evidence archive: #{error.message}"
  end
end
