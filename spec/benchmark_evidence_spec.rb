# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"

RSpec.describe "benchmark evidence validation" do
  def run_checker(directory)
    Open3.capture3(
      RbConfig.ruby,
      File.expand_path("../script/check_benchmark_evidence", __dir__),
      File.join(directory, "evidence.json")
    )
  end

  def write_manifest(directory, files)
    File.write(
      File.join(directory, "evidence-manifest.json"),
      JSON.generate(
        "schema_version" => 1,
        "harness_revision" => "0" * 40,
        "source_revisions" => { "before" => "0" * 40, "after" => "0" * 40 },
        "files" => files
      )
    )
  end

  it "accepts generated stdlib_json evidence filenames" do
    Dir.mktmpdir("json5-benchmark-evidence-name") do |directory|
      name = "json-compact-1m-stdlib_json-before.json"
      File.write(File.join(directory, name), "{}")
      evidence = File.join(directory, "evidence.json")
      File.write(evidence, JSON.generate("schema_version" => 1))
      write_manifest(
        directory,
        name => Digest::SHA256.file(File.join(directory, name)).hexdigest,
        "evidence.json" => Digest::SHA256.file(evidence).hexdigest
      )

      _stdout, stderr, status = run_checker(directory)

      expect(status).not_to be_success
      expect(stderr).not_to include("invalid benchmark evidence file name")
    end
  end

  it "rejects raw evidence changed after the digest manifest was written" do
    Dir.mktmpdir("json5-benchmark-evidence-digest") do |directory|
      name = "evidence.json"
      path = File.join(directory, name)
      File.write(path, JSON.generate("schema_version" => 1))
      digest = Digest::SHA256.file(path).hexdigest
      write_manifest(directory, name => digest)
      File.write(path, JSON.generate("schema_version" => 1, "tampered" => true))

      _stdout, stderr, status = run_checker(directory)

      expect(status).not_to be_success
      expect(stderr).to include("benchmark evidence file digest mismatch: evidence.json")
    end
  end
end
