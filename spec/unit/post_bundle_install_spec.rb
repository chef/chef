require "rspec"
require "tmpdir"
require "fileutils"
require "open3"
require "rbconfig"
require "rubygems/package"
require "zlib"

describe "post-bundle-install" do
  {
    ":hammer_and_wrench: sles-12-x86_64" => false,
    ":hammer_and_wrench: sles-15-x86_64" => true,
    "sles-12 detected from os-release without BUILDKITE_LABEL" => false,
  }.each do |label, installs_remote_config|
    it "keeps the bundled ffi version when reinstalling Ohai for #{label}" do
      skip "fixture requires a POSIX shell" if RbConfig::CONFIG["host_os"] =~ /mswin|mingw/
      # post-bundle-install.rb always uses --ignore-dependencies on AIX, so the SLES 15 dependency-resolving path is not exercised there
      skip "AIX never resolves Ohai dependencies" if installs_remote_config && RUBY_PLATFORM.include?("aix")

      Dir.mktmpdir do |dir|
        repo = File.join(dir, "repository")
        home = File.join(dir, "home")
        gem_home = File.join(dir, "gems")
        git_gem = File.join(gem_home, "bundler", "gems", "ohai-abcdef123456")
        bin = File.join(dir, "bin")
        FileUtils.mkdir_p([File.join(repo, "gems"), home, git_gem, bin])
        File.write(File.join(home, ".gemrc"), ":sources:\n- file://#{repo}\n")
        File.write(File.join(bin, "gem"), <<~SH)
          #!/bin/sh
          if [ "$1" = info ]; then exit 0; fi
          exec "#{File.join(File.dirname(RbConfig.ruby), "gem")}" "$@"
        SH
        FileUtils.chmod(0o755, File.join(bin, "gem"))

        # RubyGems needs URI even when packaging has replaced its default gem.
        uri = Gem::Specification.find_by_name("uri")
        unless uri.default_gem?
          FileUtils.mkdir_p([File.join(gem_home, "gems"), File.join(gem_home, "specifications")])
          FileUtils.ln_s(uri.full_gem_path, File.join(gem_home, "gems", uri.full_name))
          File.write(File.join(gem_home, "specifications", "#{uri.full_name}.gemspec"), uri.to_ruby)
        end

        build_gem = lambda do |name, version, dependencies, platform|
          spec = Gem::Specification.new do |s|
            s.name = name
            s.version = version
            s.summary = "Fixture"
            s.authors = ["Chef"]
            s.files = []
            s.platform = platform if platform
            dependencies.each { |dep, requirement| s.add_runtime_dependency(dep, requirement) }
          end
          Dir.chdir(File.join(repo, "gems")) { Gem::Package.build(spec, true) }
        end
        build_gem.call("ffi", "1.16.3", {}, nil)
        build_gem.call("ffi", "1.17.4", {}, Gem::Platform.local)
        build_gem.call("chef-config", "18.11.11", {}, nil)
        build_gem.call("chef-config", "18.11.26", {}, nil)
        quick = File.join(repo, "quick", "Marshal.4.8")
        FileUtils.mkdir_p(quick)
        specs = Dir[File.join(repo, "gems", "*.gem")].map do |path|
          spec = Gem::Package.new(path).spec
          File.binwrite(File.join(quick, "#{spec.full_name}.gemspec.rz"), Zlib::Deflate.deflate(Marshal.dump(spec)))
          [spec.name, spec.version, spec.original_platform]
        end
        { "specs" => specs, "latest_specs" => specs, "prerelease_specs" => [] }.each do |name, entries|
          Zlib::GzipWriter.open(File.join(repo, "#{name}.4.8.gz")) { |file| file.write(Marshal.dump(entries)) }
        end
        File.write(File.join(git_gem, "ohai.gemspec"), <<~GEMSPEC)
          Gem::Specification.new do |s|
            s.name = "ohai"
            s.version = "18.2.20"
            s.summary = "Fixture"
            s.authors = ["Chef"]
            s.files = []
            s.add_runtime_dependency "ffi", "~> 1.9"
            s.add_runtime_dependency "chef-config", ">= 14.12", "< 19"
          end
        GEMSPEC

        env = {
          "HOME" => home,
          "GEM_HOME" => gem_home,
          "GEM_PATH" => gem_home,
          "PATH" => "#{bin}:#{File.dirname(RbConfig.ruby)}:#{ENV.fetch("PATH")}",
          "RUBYOPT" => nil,
          "BUNDLE_GEMFILE" => nil,
          "BUILDKITE_LABEL" => label.include?("os-release") ? nil : label,
        }
        # Do not let the host OS decide: these examples may run inside a SLES 12 container.
        os_release = File.join(dir, "os-release")
        File.write(os_release, label.include?("os-release") ? "ID=\"sles\"\nVERSION_ID=\"12.5\"\n" : "ID=\"sles\"\nVERSION_ID=\"15.5\"\n")
        env["OS_RELEASE_PATH"] = os_release
        run = lambda do |*command|
          output, status = Open3.capture2e(env, *command)
          expect(status.success?).to be(true), output
        end
        gem_command = File.join(File.dirname(RbConfig.ruby), "gem")
        run.call(gem_command, "install", File.join(repo, "gems", "ffi-1.16.3.gem"), "--local", "--no-document")
        run.call(RbConfig.ruby, File.expand_path("../../post-bundle-install.rb", __dir__))

        downloaded_configs = Dir[File.join(gem_home, "specifications", "chef-config-*.gemspec")]
        expect(downloaded_configs.empty?).to eq(!installs_remote_config)
        expect(Dir[File.join(gem_home, "specifications", "ffi-*.gemspec")].map { |path| File.basename(path) })
          .to eq(["ffi-1.16.3.gemspec"])
        expect(File.exist?(File.join(gem_home, "specifications", "ohai-18.2.20.gemspec"))).to be(true)
        run.call(gem_command, "install", File.join(repo, "gems", "chef-config-18.11.26.gem"), "--local", "--no-document")
        run.call(RbConfig.ruby, "-e", 'gem "ffi", "= 1.16.3"; gem "ohai", "= 18.2.20"')
      end
    end
  end
end
