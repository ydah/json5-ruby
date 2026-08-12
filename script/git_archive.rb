# frozen_string_literal: true

require "fileutils"
require "open3"
require "rubygems/package"

module GitArchive
  class ArchiveError < StandardError; end

  module_function

  def extract!(root, revision, destination)
    FileUtils.mkdir_p(destination)
    Open3.popen3("git", "-C", root, "archive", "--format=tar", revision) do |stdin, stdout, stderr, wait_thread|
      stdin.close
      Gem::Package::TarReader.new(stdout) do |tar|
        tar.each do |entry|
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
      raise ArchiveError, "cannot archive #{revision}: #{stderr.read}" unless wait_thread.value.success?
    end
  rescue Gem::Package::TarInvalidError, SystemCallError => error
    raise ArchiveError, "invalid Git archive: #{error.message}"
  end
end
