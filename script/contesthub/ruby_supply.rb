# frozen_string_literal: true

# Run at repository root on x86_64 or aarch64 GNU/Linux, outside bundle exec.
#   ruby script/contesthub/ruby_supply.rb refresh NEW_DIRECTORY
#   ruby script/contesthub/ruby_supply.rb refresh-online NEW_DIRECTORY
#   ruby script/contesthub/ruby_supply.rb verify [DIRECTORY]
#   ruby script/contesthub/ruby_supply.rb licenses [DIRECTORY]
#   ruby script/contesthub/ruby_supply.rb prepare NEW_CACHE [DIRECTORY]
# Refresh uses the local RubyGems archives, Bundler compact index and Git
# object caches. Populate these separately in a trusted connected environment;
# include the other architecture's cache parent in GEM_PATH. Only refresh-online
# can fetch missing .gem files, and still requires indexed SHA-256 checksums.
# Review the diff, especially licenseExceptions, before replacing the supply.
# For omitted notices, review the upstream release and add its exact bytes
# and provenance under ruby_licenses. Pin both the gem and text SHA-256s in
# evidence.json. Never carry a grant across releases without rechecking it.
# For a templated MIT notice retain the original bytes. Review the exact
# gemspec at the same commit (curl -qfsS URL | sha256sum), record its authors
# and credits in attribution, and compare them with the packaged gemspec.
# RUBY_SUPPLY_ARCHIVES may point to an existing trusted archives directory
# during refresh. Only reviewed Instructure releases are copied to the result.
# ruby_install bootstraps the pinned manager and calls prepare, which fetches
# third-party releases into a disposable Bundler cache, not the mirror.

require "digest"
require "fileutils"
require "json"
require "open3"
require "rubygems/package"
require "tmpdir"

lockfile = File.read("Gemfile.lock").gsub("\r\n", "\n")
manager = lockfile[/^BUNDLED WITH\n +([\d.]+)$/, 1] or abort "Missing Bundler pin"
if ARGV.first == "prepare" || Gem::Specification.find_all_by_name("bundler", manager).any?
  gem "bundler", manager
end
require "bundler"

class RubySupply
  REGISTRY = "https://rubygems.org/"
  PLATFORMS = %w[x86_64-linux aarch64-linux].freeze
  NOTICES = %r{(?:\A|/)(?:[\w.-]+[-_.])?(?:unlicen[sc]e|licen[sc]es?|copying|copyright|notice)(?:[-_.][\w.-]+)?(?<!\.rb)(?<!\.js)(?<!\.css)\z}i
  DEFAULT_DIR = "vendor/contesthub/ruby"
  # Reviewed source repositories, not author addresses. An employee's
  # personal project (e.g. redis-scripting) is not an Instructure release.
  INSTRUCTURE = %w[
    activerecord-pg-extensions after_transaction_commit aroi canvas_link_migrator
    encrypted_cookie_store-instructure folio-pagination gergich guardrail
    inst-jobs inst-jobs-autoscaling inst-jobs-statsd inst_access inst_statsd
    nokogiri-xmlsec-instructure once-ler outrigger saml2 sentry-inst_jobs
    switchman switchman-inst-jobs testrailtagging
  ].freeze
  INSTRUCTURE_GIT = { "stackprof" => "https://github.com/instructure/stackprof.git" }.freeze
  INSTRUCTURE_REPO = %r{\Ahttps?://github\.com/instructure/}i

  def initialize(lockfile, arguments)
    @command = arguments.shift
    @cache = Pathname(arguments.shift).expand_path if @command == "prepare" && !arguments.empty?
    abort "Expected refresh[-online] DIR, verify [DIR], licenses [DIR] or prepare CACHE [DIR]" unless
      arguments.length <= 1 && case @command
                               when "prepare" then @cache
                               when "refresh", "refresh-online" then arguments.one?
                               when "verify", "licenses" then true
                               end
    @root = Pathname(arguments.shift || DEFAULT_DIR).expand_path
    @refresh = @command.start_with?("refresh")
    @lock = Bundler::LockfileParser.new(lockfile)
    @checksums = {}
    @packages = []
    @exceptions = []
    @evidence_dir = Pathname(__dir__) / "ruby_licenses"
    @evidence = JSON.parse((@evidence_dir / "evidence.json").read)
    @git_sources = []
    @archives = Pathname(ENV.fetch("RUBY_SUPPLY_ARCHIVES", "#{DEFAULT_DIR}/archives"))
  end

  def run
    abort "Expected GNU/Linux and both Linux lock targets" unless PLATFORMS.include?(RUBY_PLATFORM.delete_suffix("-gnu")) &&
      (PLATFORMS - @lock.platforms.map(&:to_s)).empty?
    abort "Unexpected RubyGems source" unless @lock.sources.grep(Bundler::Source::Rubygems).flat_map(&:remotes).map(&:to_s).uniq == [REGISTRY]
    if @refresh
      Dir.mkdir(@root, 0o700)
      (@root / "archives").mkdir
      (@root / "licenses").mkdir
    else
      @expected = (@root / "SHA256SUMS").each_line.to_h do |line|
        digest, path = line.chomp.split("  ", 2)
        [path, digest]
      end
      inventory = (@root / "inventory.json").binread
      abort "Checksum mismatch: inventory.json" unless Digest::SHA256.hexdigest(inventory) == @expected.fetch("inventory.json")
      @inventory = JSON.parse(inventory).fetch("packages").to_h { |pkg| [pkg.fetch("source"), pkg] }
    end

    selected_specs.each do |spec|
      case spec.source
      when Bundler::Source::Git then git_gem(spec)
      when Bundler::Source::Path then path_gem(spec)
      when Bundler::Source::Rubygems then registry_gem(spec.name, spec.version.to_s, spec.platform.to_s)
      else abort "Unsupported source for #{spec.name}"
      end
    end
    registry_gem("bundler", @lock.bundler_version.to_s, "ruby")
    multilock
    @packages.sort_by! { |package| package.values_at(:name, :platform) }
    manifest = { platforms: PLATFORMS, lockfiles: lockfiles, packages: @packages, licenseExceptions: @exceptions.uniq.sort }
    metadata(".gitattributes", "* text eol=lf\narchives/* binary\n")
    metadata("inventory.json", JSON.pretty_generate(manifest) + "\n")
    metadata("bom.cdx.json", JSON.pretty_generate(cyclonedx) + "\n")
    metadata("SHA256SUMS", @checksums.sort.map { |file, sha| "#{sha}  #{file}\n" }.join)
    expected = @checksums.keys + ["archives", "licenses", "SHA256SUMS"]
    actual = @root.glob("**/*", File::FNM_DOTMATCH) - [@root]
    abort "Unexpected supply files or symlinks" unless actual.none?(&:symlink?) &&
      actual.map { |file| file.relative_path_from(@root).to_s }.sort == expected.sort
    warn "#{@packages.size} Ruby components; #{@exceptions.size} unresolved license records (see inventory.json)"
    abort @exceptions.sort.join("\n") if @command == "licenses" && @exceptions.any?
    prepare if @cache
  ensure
    FileUtils.remove_entry(@scratch) if @scratch
  end

  private

  def selected_specs
    @selected_specs ||= @lock.specs.group_by(&:name).sort.flat_map do |name, variants|
      PLATFORMS.map do |platform|
        matches = variants.select { |s| s.platform.to_s.delete_suffix("-gnu") == platform }
        matches = variants.select { |s| s.platform.to_s == "ruby" } if matches.empty?
        abort "No unique #{platform} artifact for #{name}" unless matches.one?
        matches.first
      end.uniq
    end
  end

  def lockfiles
    # ruby_install creates the active plugin lock as an identical copy.
    files = ["Gemfile.lock", *Dir.glob("Gemfile.rails*.lock")]
    hashes = files.to_h do |file|
      [file, Digest::SHA256.hexdigest(File.binread(file).gsub("\r\n", "\n"))]
    end
    abort "Separate Rails resolution needs its own supply" unless hashes.values.uniq.one?
    hashes.except("Gemfile.rails80.plugins.lock")
  end

  def metadata(file, bytes)
    path = @root / file
    if @refresh
      path.binwrite(bytes)
    elsif path.binread != bytes.b
      abort "Stale or modified #{file}"
    end
    @checksums[file] = Digest::SHA256.hexdigest(bytes) unless file == "SHA256SUMS"
  end

  def archive(filename)
    abort "Invalid artifact name" unless filename.match?(/\A[\w.+-]+\z/)
    relative = "archives/#{filename}"
    path = @root / relative
    expected = @refresh ? yield(path) : @expected.fetch(relative)
    abort "Missing or unsafe archive: #{filename}" unless path.file? && !path.symlink?
    digest = Digest::SHA256.file(path).hexdigest
    abort "Checksum mismatch: #{filename}" unless expected == digest
    @checksums[relative] = digest
    path
  end

  def record(name, version, platform, source, licenses, notices, archive: nil, **attrs)
    role = if %w[bundler bundler-multilock].include?(name)
             "package-manager"
           elsif @lock.dependencies.key?(name)
             "direct"
           else
             "transitive"
           end
    if archive && (licenses.empty? || notices.empty?)
      abort "Missing license evidence for vendored #{name} #{version}"
    end
    @exceptions << "#{name}: missing license declaration" if licenses.empty?
    @exceptions << "#{name}: missing license file" if notices.empty?
    if archive
      file = archive.relative_path_from(@root).to_s
      attrs.merge!(archive: file, sha256: @checksums.fetch(file))
    end
    @packages << { name:, version:, platform:, role:, source:, licenses: licenses.sort, notices: notices.sort, **attrs }
  end

  def registry_gem(name, version, platform)
    suffix = platform == "ruby" ? version : "#{version}-#{platform}"
    filename = "#{name}-#{suffix}.gem"
    abort "Invalid gem filename" unless filename.match?(/\A[\w.+-]+\z/)
    source = "#{REGISTRY}gems/#{filename}"
    evidence = @evidence[filename]
    vendored = INSTRUCTURE.include?(name)
    if INSTRUCTURE_GIT.key?(name) || (!vendored && name.match?(/instructure/i))
      abort "Review Instructure registry ownership of #{filename}"
    end
    attrs = {}
    attrs[:maintainer] = "Instructure" if vendored
    attrs[:licenseEvidence] = evidence if evidence
    if @refresh || vendored
      path, checksum = registry_archive(filename, name, suffix) if @refresh
      if vendored
        path = archive(filename) do |target|
          FileUtils.copy_file(path, target)
          checksum
        end
        attrs[:archive] = path
      else
        abort "Checksum mismatch: #{filename}" unless Digest::SHA256.file(path).hexdigest == checksum
        attrs[:sha256] = checksum
      end
      spec = Gem::Package.new(path.to_s).spec
      abort "Unexpected gem identity: #{filename}" unless spec.file_name == filename
      repos = [spec.metadata["source_code_uri"], spec.homepage].compact
      if vendored ? !repos.first&.match?(INSTRUCTURE_REPO) : repos.any?(INSTRUCTURE_REPO)
        abort "Review Instructure ownership of #{filename}: #{repos.join(", ")}"
      end
      attrs[:repository] = repos.first if vendored
      licenses, notices = license_evidence(path, spec, evidence&.[]("packagedNotice"))
    else
      pkg = @inventory.fetch(source)
      attrs[:sha256] = pkg.fetch("sha256")
      if pkg["maintainer"] == "Instructure" || pkg["repository"]&.match?(INSTRUCTURE_REPO)
        abort "Unclassified Instructure package: #{filename}"
      end
      licenses = pkg.fetch("licenses")
      notices = pkg.fetch("notices")
    end
    if evidence
      supplement(filename, attrs[:sha256] || @checksums.fetch("archives/#{filename}"), licenses, notices, evidence, spec)
    end
    record(name, version, platform, source, licenses, notices, **attrs)
  end

  def registry_archive(filename, name, suffix)
    index = Bundler.user_cache / "compact_index" / "rubygems.org.443.29b0360b937aa4d161703e6160654e47"
    info = if name.match?(/[^a-z0-9_-]/)
             index / "info-special-characters" / "#{name}-#{Digest::MD5.hexdigest(name)}"
           else
             index / "info" / name
           end
    line = info.each_line.find { |row| row.start_with?("#{suffix} ") }
    checksum = line&.[](/[|,]checksum:([a-f0-9]{64})(?:,|$)/, 1) or abort "Missing registry checksum for #{filename}"
    cached = [@archives / filename, *Gem.path.map { |dir| File.join(dir, "cache", filename) }].find { |file| File.file?(file) }
    return [Pathname(cached), checksum] if cached
    abort "Missing #{filename} from RubyGems cache" unless @command == "refresh-online"
    @scratch ||= Pathname(Dir.mktmpdir)
    target = @scratch / filename
    system("curl", "-q", "--proto", "=https", "--fail", "--silent", "--show-error",
           "--max-time", "120", "--output", target.to_s, "#{REGISTRY}gems/#{filename}", exception: true)
    [target, checksum]
  end

  # These are reviewed inputs, not a network fallback. Copy the notices into
  # the independently checksummed supply and reproduce them on verification.
  def supplement(filename, sha256, licenses, notices, evidence, spec)
    abort "Unresolved license evidence for #{filename}" if evidence.key?("unresolved")
    abort "Stale license evidence for #{filename}" unless evidence.fetch("archiveSha256") == sha256
    declaration = evidence.fetch("license")
    files = evidence.fetch("files")
    abort "Missing license text for #{filename}" if files.empty?
    files.each do |item|
      name = item.fetch("file")
      abort "Invalid license filename" unless name.match?(/\A[\w-]+(?:\.[\w-]+)+\z/)
      file = "licenses/#{name}"
      notices << file unless notices.include?(file)
      if @checksums.key?(file)
        abort "Conflicting license checksum: #{name}" unless @checksums.fetch(file) == item.fetch("sha256")
        next
      end
      bytes = (@evidence_dir / name).binread
      abort "License checksum mismatch: #{name}" unless !bytes.empty? && Digest::SHA256.hexdigest(bytes) == item.fetch("sha256")
      metadata(file, bytes)
      if declaration == "MIT" && bytes.match?(/<copyright holders>|TODO: Write your name/i)
        attribution(spec, item.fetch("source"), evidence.fetch("attribution"), notices)
      end
      # An upstream MIT grant can supply a missing declaration. A generic
      # license text, unlike the project's own release, cannot establish one.
      if licenses.empty? && evidence.key?("tag") && bytes.include?("Permission is hereby granted, free of charge") &&
         bytes.include?("THE SOFTWARE IS PROVIDED")
        licenses << "MIT"
      end
    end
    abort "License declaration mismatch for #{filename}" unless licenses == [declaration]
  end

  # Authorship is not a copyright claim. Keep the release's MIT text intact
  # and distribute the gemspec attribution alongside it, never in its place.
  def attribution(spec, license_url, evidence, notices)
    source = evidence.fetch("gemspec")
    authors = evidence.fetch("authors")
    credit = evidence["credit"]
    unless source == "#{File.dirname(license_url)}/#{spec.name}.gemspec" &&
           source.match?(%r{/[\da-f]{40}/}) && evidence.fetch("gemspecSha256").match?(/\A[\da-f]{64}\z/) &&
           spec.licenses == ["MIT"] && authors.any? && authors == spec.authors &&
           (!credit || spec.description.include?(credit))
      abort "Gemspec attribution mismatch for #{spec.file_name}"
    end
    file = "licenses/#{spec.name}.NOTICE"
    metadata(file, <<~NOTICE)
      #{spec.name} #{spec.version} — supplemental attribution
      Authors listed in the MIT-licensed gemspec: #{authors.join(", ")}
      #{credit}
      Source: #{source}
      SHA-256: #{evidence.fetch("gemspecSha256")}

      The accompanying upstream MIT notice is reproduced verbatim, including
      its unfilled fields. Author credits do not identify copyright holders.
    NOTICE
    notices << file
  end

  # Read the actual payload rather than trusting a list of files in metadata.
  # Some older gems include the entire license in a README, or omit the
  # gemspec license field. A link or a short declaration alone is not a copy.
  def license_evidence(path, spec, packaged_notice)
    licenses = spec.licenses.reject { |name| ["", "Nonstandard"].include?(name) }
    notices = []
    File.open(path, "rb") do |io|
      Gem::Package::TarReader.new(io).seek("data.tar.gz") do |data|
        Gem::Package::TarReader.new(Zlib::GzipReader.new(data)).each do |entry|
          next unless entry.file? && entry.size.positive?
          file = entry.full_name
          if file.match?(NOTICES)
            notices << file
            next if licenses.any? || file.include?("/")
          elsif file != packaged_notice && !file.match?(%r{\A(?:README(?:\.\w+)?|lib/[^/]+\.rb)\z}i)
            next
          end
          text = entry.read(128 * 1024)
          if file == packaged_notice
            abort "Missing copyright in #{spec.file_name}: #{file}" unless text.match?(/copyright/i)
            notices << file
          end
          if text.include?("Permission is hereby granted, free of charge") && text.include?("THE SOFTWARE IS PROVIDED")
            licenses << "MIT" if licenses.empty?
            notices << file
          elsif licenses.empty?
            case text
            when /Mozilla Public License, version 2\.0/i then licenses << "MPL-2.0"
            when /Apache License\s+Version 2\.0/i then licenses << "Apache-2.0"
            when /GNU Affero General Public License.*version 3/im then licenses << "AGPL-3.0-only"
            when /Redistribution and use in source and binary forms.*Neither the name/im then licenses << "BSD-3-Clause"
            when /License::\s+GNU GPL version 2/ then licenses << "GPL-2.0-only"
            when /Released under the MIT license/i then licenses << "MIT"
            end
          end
        end
      end
    end
    abort "Missing packaged notice for #{spec.file_name}" if packaged_notice && !notices.include?(packaged_notice)
    [licenses, notices.uniq]
  end

  def git(dir, *args, input: "")
    output, status = Open3.capture2("git", "-C", dir.to_s, *args, stdin_data: input, binmode: true)
    abort "Git #{args.first} failed in #{dir}" unless status.success?
    output
  end

  # Pack just one commit and its complete tree. Never copy remotes, reflogs,
  # checkout changes, installed extensions, credentials or unrelated history.
  def git_gem(spec)
    source = spec.source
    revision = source.options.fetch("revision")
    abort "Unsupported Git source: #{spec.name}" unless revision.match?(/\A[0-9a-f]{40}\z/) &&
      source.uri.match?(%r{\Ahttps://github.com/[\w.-]+/[\w.-]+\.git\z}) && !source.submodules
    filename = "#{source.app_cache_dirname}.pack"
    cached = @archives / filename
    reviewed = INSTRUCTURE_GIT[spec.name]
    vendored = source.uri.match?(INSTRUCTURE_REPO)
    if vendored || reviewed || INSTRUCTURE.include?(spec.name) || spec.name.match?(/instructure/i)
      abort "Review Instructure Git source for #{spec.name}" unless vendored && reviewed == source.uri
    end
    if vendored
      archive = archive(filename) do |target|
        if cached.file?
          FileUtils.copy_file(cached, target)
        else
          repo = source.cache_path
          tree = git(repo, "rev-list", "--objects", "--no-object-names", "#{revision}^{tree}")
          target.binwrite(git(repo, "pack-objects", "--stdout", "--threads=1", "--no-reuse-object", input: "#{revision}\n#{tree}"))
        end
        Digest::SHA256.file(target).hexdigest
      end
    elsif !@refresh
      pkg = @inventory.fetch(source.uri)
      record(spec.name, spec.version.to_s, "ruby", source.uri, pkg.fetch("licenses"), pkg.fetch("notices"),
             revision:, sha256: pkg.fetch("sha256"))
      @git_sources << [spec, nil, revision]
      return
    end
    Dir.mktmpdir do |dir|
      if archive || cached.file?
        unpack_git(dir, archive || cached, revision)
      else
        dir = source.cache_path
      end
      files = git(dir, "ls-tree", "-r", "--name-only", revision).lines(chomp: true)
      abort "Missing gemspec for #{spec.name}" unless files.include?("#{spec.name}.gemspec")
      notices = files.grep(NOTICES)
      declaration = git(dir, "show", "#{revision}:#{spec.name}.gemspec")[/\.license\s*=\s*['"]([^'"]+)/, 1]
      if !declaration && notices.include?("LICENSE") && git(dir, "show", "#{revision}:LICENSE").include?("MIT License")
        declaration = "MIT"
      end
      details = vendored ? { maintainer: "Instructure", archive: } : { sha256: git_digest(dir, revision) }
      record(spec.name, spec.version.to_s, "ruby", source.uri, Array(declaration), notices, revision:, **details)
    end
    @git_sources << [spec, archive, revision]
  end

  # A network fetch can legally use different packing and compression. Hash
  # the pinned commit and its raw tree objects in a stable order instead.
  def git_digest(dir, revision)
    objects = git(dir, "rev-list", "--objects", "--no-object-names", "#{revision}^{tree}").lines.sort.join
    Digest::SHA256.hexdigest(git(dir, "cat-file", "--batch", input: "#{revision}\n#{objects}"))
  end

  def unpack_git(dir, archive, revision)
    git(dir, "init", "-q")
    File.write(File.join(dir, ".git/shallow"), "#{revision}\n")
    git(dir, "index-pack", "--stdin", input: archive.binread)
    git(dir, "fsck", "--no-dangling", "--no-reflogs", revision)
  end

  def path_gem(spec)
    dir = spec.source.path.to_s
    dir = "gems/#{spec.name}" if dir == "gems"
    abort "Missing local gem: #{spec.name}" unless dir.match?(%r{\Agems/(?:plugins/)?[\w-]+\z}) && File.file?("#{dir}/#{spec.name}.gemspec")
    local_source(spec.name, spec.version.to_s, dir)
  end

  def multilock
    dir = "vendor/gems/bundler-multilock"
    version = File.read("#{dir}/lib/bundler/multilock/version.rb")[/VERSION = "([\d.]+)"/, 1]
    abort "Bundler plugin pin mismatch" unless version && File.read("Gemfile").include?(%Q{plugin "bundler-multilock", "#{version}"})
    local_source("bundler-multilock", version, dir)
  end

  def local_source(name, version, dir)
    digest = Digest::SHA256.new
    files = Dir.glob("#{dir}/**/*", File::FNM_DOTMATCH).reject { |file| File.directory?(file) }
    files.each do |file|
      abort "Unexpected symlink: #{file}" if File.symlink?(file)
      bytes = File.binread(file)
      bytes.gsub!("\r\n", "\n") unless bytes.include?("\0")
      digest << file << "\0" << Digest::SHA256.digest(bytes)
    end
    notices = files.grep(NOTICES)
    licenses = []
    gemspec = "#{dir}/#{name}.gemspec"
    declared = File.read(gemspec)[/\.license\s*=\s*"([^"]+)"/, 1] if File.file?(gemspec)
    licenses << declared if declared && declared != "AGPL"
    notices.each do |file|
      text = File.binread(file)
      licenses << "MIT" if text.include?("Permission is hereby granted, free of charge")
      licenses << "AGPL-3.0-only" if text.include?("Affero General Public License")
    end
    if licenses.empty? || licenses.include?("AGPL-3.0-only")
      licenses << "AGPL-3.0-only"
      notices << "LICENSE"
      digest << Digest::SHA256.digest(File.binread("LICENSE").gsub("\r\n", "\n"))
    end
    @exceptions << "#{name}: conflicting license evidence" if licenses.uniq.size > 1
    record(name, version, "ruby", dir, licenses.uniq, notices, sha256: digest.hexdigest)
  end

  def cyclonedx
    refs = @packages.group_by { |pkg| pkg[:name] }.transform_values do |variants|
      variants.map { |pkg| "#{pkg[:name]}:#{pkg[:platform]}" }
    end
    edges = selected_specs.to_h { |spec| ["#{spec.name}:#{spec.platform}", spec.dependencies.map(&:name)] }
    dependencies = []
    components = @packages.map do |pkg|
      name = pkg.fetch(:name)
      version = pkg.fetch(:version)
      props = pkg.slice(:role, :platform, :source, :revision, :archive, :maintainer, :repository).map { |k, v| { name: "contesthub:#{k}", value: v } }
      ref = "#{name}:#{pkg[:platform]}"
      children = edges.fetch(ref, []).flat_map { |child| refs.fetch(child) }
      children.select! { |child| child.end_with?(":ruby") || child.include?(pkg[:platform].delete_suffix("-gnu")) } unless pkg[:platform] == "ruby"
      dependencies << { ref:, dependsOn: children.uniq.sort }
      purl = "pkg:gem/#{name}@#{version}"
      purl += "?platform=#{pkg[:platform]}" unless pkg[:platform] == "ruby"
      { type: "library", "bom-ref": ref, name:, version:, purl:,
        hashes: [{ alg: "SHA-256", content: pkg.fetch(:sha256) }], properties: props,
        licenses: pkg.fetch(:licenses).map { |license| { license: { name: license } } } }
    end
    { bomFormat: "CycloneDX", specVersion: "1.5", version: 1, components:, dependencies: }
  end

  def prepare
    Dir.mkdir(@cache)
    platform = RUBY_PLATFORM.delete_suffix("-gnu")
    downloads = {}
    @packages.each do |pkg|
      next unless pkg[:source].start_with?(REGISTRY) && pkg[:name] != "bundler"
      next unless ["ruby", platform].include?(pkg[:platform].delete_suffix("-gnu"))
      if pkg[:archive]
        FileUtils.copy_file(@root / pkg[:archive], @cache / File.basename(pkg[:archive]))
      else
        downloads[pkg[:source]] = pkg[:sha256]
      end
    end
    system("curl", "-q", "--proto", "=https", "--fail", "--fail-early", "--silent", "--show-error",
           "--max-time", "120", "--parallel", "--parallel-max", "8", "--remote-name-all",
           *downloads.keys, chdir: @cache, exception: true)
    downloads.each do |url, expected|
      abort "Checksum mismatch: #{url}" unless Digest::SHA256.file(@cache / File.basename(url)).hexdigest == expected
    end
    @git_sources.each do |spec, archive, revision|
      directory = @cache / spec.source.app_cache_dirname
      directory.mkdir
      if archive
        unpack_git(directory, archive, revision)
      else
        git(directory, "init", "-q")
        git(directory, "fetch", "--quiet", "--no-tags", "--depth=1", spec.source.uri, revision)
        abort "Checksum mismatch: #{spec.name}" unless git_digest(directory, revision) == @inventory.fetch(spec.source.uri).fetch("sha256")
      end
      git(directory, "checkout", "-q", "--detach", revision)
      # Several upstream gemspecs call git ls-files. Serialize while the
      # complete, pinned Git index is present, as bundle cache does.
      file = directory / "#{spec.name}.gemspec"
      gemspec = Bundler.load_gemspec(file)
      abort "Wrong Git gem: #{spec.name}" unless gemspec&.name == spec.name && gemspec.version == spec.version
      file.write(gemspec.to_ruby)
      FileUtils.remove_entry(directory / ".git")
    end
  end
end

RubySupply.new(lockfile, ARGV).run
