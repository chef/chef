# on Windows, the directory location starts with "(eval at " because it's
# being evaled in
file_directory = File.dirname(__FILE__).gsub("(eval at ", "")
$:.unshift(File.join(file_directory, "lib"))
vs_path = File.expand_path("chef-utils/lib/chef-utils/version_string.rb", __dir__)

if File.exist?(vs_path)
  # include chef-utils/lib in the path if we're inside of chef vs. chef-utils gem
  # but add it to the end of the search path
  $: << File.join(file_directory, "chef-utils", "lib")
end
# if the path doesn't exist then we're just in the wild gem and not in the git repo
require "chef-utils/version_string"
require "chef/version"

Gem::Specification.new do |s|
  s.name = "chef"
  s.version = Chef::VERSION
  s.platform = Gem::Platform::RUBY
  s.extra_rdoc_files = ["README.md", "LICENSE"]
  s.summary = "A systems integration framework, built to bring the benefits of configuration management to your entire infrastructure."
  s.description = s.summary
  s.license = "Apache-2.0"
  s.author = "Adam Jacob"
  s.email = "adam@chef.io"
  s.homepage = "https://www.chef.io"

  # help dependabot by specifying a default. If the default is in
  # the 'else', dependabot misses it and falls back to a very old ruby
  s.required_ruby_version = ">= 3.1.0"
  if RUBY_PLATFORM =~ /aix/
    s.required_ruby_version = ">= 3.0.3"
  end

  s.add_dependency "chef-config", "= #{Chef::VERSION}"
  s.add_dependency "chef-utils", "= #{Chef::VERSION}"
  s.add_dependency "train-core", "~> 3.13", ">= 3.13.4"
  s.add_dependency "train-winrm", "~> 0.4.0"
  s.add_dependency "train-rest", ">= 0.4.1" # target mode with rest APIs

  s.add_dependency "license-acceptance", ">= 1.0.5", "< 3"
  s.add_dependency "mixlib-cli", ">= 2.1.1", "< 3.0"
  s.add_dependency "mixlib-log", ">= 2.0.3", "< 3.2"
  s.add_dependency "mixlib-authentication", ">= 2.1", "< 4"
  s.add_dependency "mixlib-shellout", ">= 3.1.1", "< 4.0"
  s.add_dependency "mixlib-archive", ">= 0.4", "< 2.0"
  s.add_dependency "ohai", ">= 18.0", "< 20"

  # AIX Gemfile.aix.lock uses this, but currently a manual process
  if RUBY_PLATFORM.include?("aix") || ENV["GENERATE_AIX"] == "true"
    s.add_dependency "inspec-core", ">= 5", "< 8"
  else
    s.add_dependency "inspec-core", ">= 5", "< 8"
  end

  s.add_dependency "ffi", ">= 1.15.5", "< 1.18.0"
  # ffi-yajl has a stale version in 3.0.0 specifically that is in use. 3.0.1 and higher is ok again
  s.add_dependency "ffi-yajl", ">= 2.2", "!= 3.0.0", "< 4.0"
  s.add_dependency "net-sftp", ">= 2.1.2", "< 5.0" # remote_file resource
  s.add_dependency "net-ftp" # remote_file resource
  s.add_dependency "erubis", "~> 2.7" # template resource / cookbook syntax check
  s.add_dependency "diff-lcs", ">= 1.2.4", "!= 1.4.0", "< 2.1.0" # 1.4 breaks output. Used in lib/chef/util/diff
  s.add_dependency "ffi-libarchive", "~> 1.0", ">= 1.0.3" # archive_file resource
  s.add_dependency "chef-zero", "~> 15.1.11"
  s.add_dependency "chef-vault" # chef-vault resources and helpers

  s.add_dependency "plist", "~> 3.2" # launchd, dscl/mac user, macos_userdefaults, osx_profile and plist resources
  s.add_dependency "iniparse", "~> 1.4" # systemd_unit resource
  s.add_dependency "addressable"
  s.add_dependency "syslog-logger", "~> 1.6"
  s.add_dependency "uuidtools", ">= 2.1.5", "< 4.0" # osx_profile resource
  s.add_dependency "unf_ext", ">= 0.0.8.2", "< 0.0.10.0" # older platforms
  s.add_dependency "uri", ">= 1.0.4", "< 1.2.0" # This is used by net-http. We are forcing a version to get past a CVE in 1.0.2
  s.add_dependency "corefoundation", "~> 0.3.4" # macos_userdefaults resource

  s.add_dependency "proxifier2", "~> 1.1"

  # 1.219 depends (transitively) on bigdecimal 4.1.2 which dodesn't compile
  # on CentOS7
  s.add_dependency "aws-sdk-s3", ">= 1.218.0", "< 1.219.0"
  # aws-sdk-core, nori and crack depend on bigdecimal without an upper bound.
  # 4.1.2+ uses __has_include in missing/dtoa.c which GCC 4.8 (EL7) can't compile.
  s.add_dependency "bigdecimal", ">= 3.1.9", "< 4.1.2"
  s.add_dependency "aws-sdk-secretsmanager", "~> 1.46"
  s.add_dependency "vault", ">= 0.18.2", "< 0.21.0" # hashi vault official client gem

  s.bindir = "bin"
  s.executables = %w{ }

  s.require_paths = %w{ lib }
  s.files = %w{Gemfile Rakefile LICENSE README.md} +
    Dir.glob("{lib}/**/*", File::FNM_DOTMATCH).reject { |f| File.directory?(f) } +
    Dir.glob("*.gemspec")

  s.metadata = {
    "bug_tracker_uri" => "https://github.com/chef/chef/issues",
    "changelog_uri" => "https://github.com/chef/chef/blob/main/CHANGELOG.md",
    "documentation_uri" => "https://docs.chef.io/",
    "homepage_uri" => "https://www.chef.io",
    "mailing_list_uri" => "https://discourse.chef.io/",
    "source_code_uri" => "https://github.com/chef/chef/",
  }
end
