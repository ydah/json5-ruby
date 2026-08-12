# frozen_string_literal: true

require "open3"

module GitTreeVerifier
  class VerificationError < StandardError; end

  module_function

  def resolve(root, revision = "HEAD")
    output, error, status = Open3.capture3("git", "-C", root, "rev-parse", "#{revision}^{commit}")
    raise VerificationError, "cannot resolve #{revision}: #{error}" unless status.success?

    output.strip
  end

  def tracked_paths(root, revision: "HEAD")
    output, error, status = Open3.capture3("git", "-C", root, "ls-tree", "-rz", "--full-tree", revision)
    raise VerificationError, "cannot enumerate #{revision}: #{error}" unless status.success?

    output.split("\0").to_h do |record|
      metadata, path = record.split("\t", 2)
      mode, type, object = metadata.split(" ", 3)
      raise VerificationError, "unsupported Git tree entry #{path.inspect}" unless type == "blob"

      [path, { mode: mode, object: object }]
    end
  end

  def verify!(root, revision: "HEAD", paths: nil, reject_extra_files: false)
    root = File.realpath(root)
    resolved = resolve(root, revision)
    head = resolve(root)
    raise VerificationError, "checkout HEAD #{head} does not match #{resolved}" unless head == resolved

    entries = tracked_paths(root, revision: resolved)
    selected = paths ? paths.to_h { |path| [path, entries.fetch(path)] } : entries
    selected.each do |relative, entry|
      path = File.join(root, relative)
      raise VerificationError, "tracked path is missing: #{relative}" unless File.file?(path) || File.symlink?(path)
      raise VerificationError, "tracked symlink is not allowed: #{relative}" if File.symlink?(path)
      expected_executable = entry.fetch(:mode) == "100755"
      actual_executable = (File.stat(path).mode & 0o111).positive?
      raise VerificationError, "tracked mode differs from #{resolved}: #{relative}" unless
        expected_executable == actual_executable
      blob, error, status = Open3.capture3("git", "-C", root, "cat-file", "blob", entry.fetch(:object))
      raise VerificationError, "cannot read Git blob for #{relative}: #{error}" unless status.success?
      raise VerificationError, "tracked bytes differ from #{resolved}: #{relative}" unless File.binread(path) == blob.b
    end

    extras, error, status = Open3.capture3("git", "-C", root, "ls-files", "-z", "--others", "--exclude-standard")
    raise VerificationError, "cannot enumerate untracked files: #{error}" unless status.success?
    untracked = extras.split("\0")
    raise VerificationError, "checkout has untracked files: #{untracked.join(', ')}" unless untracked.empty?

    if reject_extra_files
      git_metadata = File.join(root, ".git")
      actual = Dir.glob(File.join(root, "**/*"), File::FNM_DOTMATCH).filter_map do |path|
        next if path == git_metadata || path.start_with?("#{git_metadata}#{File::SEPARATOR}")
        next unless File.file?(path) || File.symlink?(path)

        path.delete_prefix("#{root}#{File::SEPARATOR}")
      end
      extras = actual - entries.keys
      raise VerificationError, "checkout has untracked, ignored, or symlinked files: #{extras.join(', ')}" unless extras.empty?
    end

    resolved
  rescue KeyError => error
    raise VerificationError, "path is not tracked by #{resolved || revision}: #{error.key}"
  end
end
