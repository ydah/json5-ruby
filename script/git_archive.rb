# frozen_string_literal: true

require "fileutils"
require "open3"
require "rubygems/package"
require "stringio"

module GitArchive
  class ArchiveError < StandardError; end

  module_function

  def extract!(root, revision, destination)
    FileUtils.mkdir_p(destination)
    archive, error, status = Open3.capture3("git", "-C", root, "archive", "--format=tar", revision)
    raise ArchiveError, "cannot archive #{revision}: #{error}" unless status.success?
    Gem::Package::TarReader.new(StringIO.new(archive.b)) do |tar|
      tar.each do |entry|
        next if entry.full_name == "pax_global_header" && entry.header.typeflag == "g"

        path = File.join(destination, entry.full_name)
        if entry.directory?
          FileUtils.mkdir_p(path)
        elsif entry.file?
          FileUtils.mkdir_p(File.dirname(path))
          File.binwrite(path, entry.read)
          File.chmod(entry.header.mode & 0o777, path)
        else
          raise ArchiveError, "Git archive contains a link or special file"
        end
      end
    end
  rescue Gem::Package::TarInvalidError, SystemCallError => error
    raise ArchiveError, "invalid Git archive: #{error.message}"
  end
end
