# frozen_string_literal: true

# Offline: ruby script/contesthub/ruby_supply.rb verify [MIRROR]
require "bundler"
require "fileutils"
require "tmpdir"

# Keep ownership independent of mirror contents: dropping an archive must never
# silently turn a local dependency into a RubyGems download.
INSTRUCTURE = %w[
  activerecord-pg-extensions after_transaction_commit aroi canvas_link_migrator
  encrypted_cookie_store-instructure folio-pagination gergich guardrail
  inst-jobs inst-jobs-autoscaling inst-jobs-statsd inst_access inst_statsd
  nokogiri-xmlsec-instructure once-ler outrigger saml2 sentry-inst_jobs
  switchman switchman-inst-jobs testrailtagging
].freeze

command, mirror = ARGV
abort "Expected verify or prepare [MIRROR]" unless %w[verify prepare].include?(command)
root = Pathname(mirror || "vendor/contesthub/ruby").realpath
lock = Bundler::LockfileParser.new(File.read("Gemfile.lock"))
registry = lock.sources.grep(Bundler::Source::Rubygems)
abort "Unexpected registry" unless registry.flat_map(&:remotes).map(&:to_s) == ["https://rubygems.org/"]
git = lock.sources.grep(Bundler::Source::Git).to_h { |source| [source.uri, source] }
stackprof = git.delete("https://github.com/instructure/stackprof.git")
abort "Unexpected Git sources" unless stackprof && git.keys == ["https://github.com/binarylogic/authlogic.git"]
revision = stackprof.revision
pack = "stackprof-#{revision[0, 12]}.pack"
gems = lock.specs.select { |spec| INSTRUCTURE.include?(spec.name) && registry.include?(spec.source) }
abort "Missing or ambiguous Instructure lock entries" unless gems.map(&:name).sort == INSTRUCTURE.sort
archives = gems.map { |spec| "#{spec.full_name}.gem" }
files = root.join("SHA256SUMS").each_line.map { |line| line.chomp.split("  ", 2).last }
expected = (archives + [pack]).map { |name| "archives/#{name}" }.sort
abort "Mirror does not match Gemfile.lock" unless files.grep(%r{\Aarchives/}).sort == expected
system("sha256sum", "--strict", "--check", "--quiet", "SHA256SUMS", chdir: root, exception: true)

Dir.mktmpdir do |tmp|
  cache = command == "prepare" ? Bundler.app_cache : Pathname(tmp)
  FileUtils.mkdir_p(cache) if command == "prepare"
  dir = cache / stackprof.app_cache_dirname
  system("git", "init", "-q", dir.to_s, exception: true)
  (dir / ".git/shallow").write("#{revision}\n")
  system("git", "index-pack", "--stdin", in: (root / "archives" / pack).to_s, chdir: dir, exception: true)
  system("git", "checkout", "-q", "--detach", revision, chdir: dir, exception: true)
  next if command == "verify"

  # As in bundle cache, evaluate git ls-files before dropping the Git index.
  gemspec = dir / "stackprof.gemspec"
  gemspec.write(Bundler.load_gemspec(gemspec).to_ruby)
  FileUtils.remove_entry(dir / ".git")
  archives.each { |name| FileUtils.copy_file(root / "archives" / name, cache / name) }
end
