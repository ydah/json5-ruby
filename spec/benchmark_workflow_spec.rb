# frozen_string_literal: true

RSpec.describe "benchmark release workflow" do
  it "runs the blocking comparison only from an immutable builder tag" do
    root = File.expand_path("..", __dir__)
    workflow = File.read(File.join(root, ".github/workflows/benchmark-gate.yml"))
    documentation = File.read(File.join(root, "benchmark/README.md"))

    expect(workflow).to include("if: startsWith(github.ref, 'refs/tags/benchmark-builder-v')")
    expect(workflow).not_to include("github.event.repository.default_branch")
    expect(documentation).to include("pinned immutable `benchmark-builder-v*`")
  end

  it "keeps exact-tree CI jobs from installing Bundler gems in the checkout" do
    root = File.expand_path("..", __dir__)
    workflow = File.read(File.join(root, ".github/workflows/main.yml"))
    jobs = %w[package benchmark].map do |job|
      workflow[/^  #{job}:.*?(?=^  [a-z][a-z0-9_-]*:|\z)/m]
    end

    expect(jobs).to all(be_a(String))
    expect(jobs).to all(include("bundler-cache: false"))
    expect(jobs).to all(include("BUNDLE_PATH: ${{ github.workspace }}/../json5-bundle"))
    expect(jobs).to all(include("bundle install --jobs 2"))
  end
end
