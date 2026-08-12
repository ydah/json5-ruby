# frozen_string_literal: true

require "fileutils"
require "tmpdir"
require_relative "../script/git_tree_verifier"

RSpec.describe GitTreeVerifier do
  def commit_repository(directory)
    system("git", "init", "-q", directory) or raise "git init failed"
    system("git", "-C", directory, "add", ".") or raise "git add failed"
    identity = {
      "GIT_AUTHOR_NAME" => "Tree Test",
      "GIT_AUTHOR_EMAIL" => "tree@example.invalid",
      "GIT_COMMITTER_NAME" => "Tree Test",
      "GIT_COMMITTER_EMAIL" => "tree@example.invalid"
    }
    system(identity, "git", "-C", directory, "commit", "-q", "-m", "fixture") or raise "git commit failed"
  end

  it "compares tracked bytes with Git objects despite assume-unchanged" do
    Dir.mktmpdir("json5-tree-verifier") do |directory|
      File.write(File.join(directory, "tracked.rb"), "ORIGINAL = true\n")
      commit_repository(directory)
      expect(described_class.verify!(directory)).to match(/\A[0-9a-f]{40}\z/)

      system("git", "-C", directory, "update-index", "--assume-unchanged", "tracked.rb") or
        raise "cannot set assume-unchanged"
      File.write(File.join(directory, "tracked.rb"), "PAYLOAD = true\n")
      status, = Open3.capture2("git", "-C", directory, "status", "--porcelain=v1")
      expect(status).to be_empty
      expect { described_class.verify!(directory) }
        .to raise_error(GitTreeVerifier::VerificationError, /tracked bytes differ/)
    end
  end

  it "can reject ignored and symlinked additions" do
    Dir.mktmpdir("json5-tree-verifier-extra") do |directory|
      File.write(File.join(directory, ".gitignore"), "ignored.rb\n")
      File.write(File.join(directory, "tracked.rb"), "TRACKED = true\n")
      commit_repository(directory)
      File.write(File.join(directory, "ignored.rb"), "PAYLOAD = true\n")

      expect { described_class.verify!(directory, reject_extra_files: true) }
        .to raise_error(GitTreeVerifier::VerificationError, /untracked, ignored, or symlinked/)
    end
  end
end
