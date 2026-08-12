# frozen_string_literal: true

require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"

RSpec.describe "benchmark runner trust boundary" do
  it "rejects a mutable revision before loading the measured library" do
    Dir.mktmpdir("json5-benchmark-run-spec") do |directory|
      library = File.join(directory, "lib")
      marker = File.join(directory, "loaded")
      FileUtils.mkdir_p(library)
      File.write(File.join(library, "json5.rb"), "File.write(#{marker.dump}, 'loaded')\n")

      _stdout, stderr, status = Open3.capture3(
        RbConfig.ruby,
        File.expand_path("../benchmark/run.rb", __dir__),
        "--library-path=#{library}",
        "--source-revision=main"
      )

      expect(status).not_to be_success
      expect(stderr).to include("source revision must be a full Git SHA")
      expect(File.exist?(marker)).to be(false)
    end
  end
end
