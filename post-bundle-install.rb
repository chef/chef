#!/usr/bin/env ruby

gem_home = Gem.paths.home

puts "fixing bundle installed gems in #{gem_home}"

# Remote builders (e.g. s390x via SSH) do not receive BUILDKITE_LABEL, so also
# identify SLES 12 from the OS itself.
def sles_12?
  return true if ENV.fetch("BUILDKITE_LABEL", "").include?("sles-12")

  os_release = ENV.fetch("OS_RELEASE_PATH", "/etc/os-release")
  return false unless File.readable?(os_release)

  content = File.read(os_release)
  content.match?(/^ID="?sles"?$/) && content.match?(/^VERSION_ID="?12(\.|")/)
end

# Install gems from git repos.  This makes the assumption that there is a <gem_name>.gemspec and
# you can simply gem build + gem install the resulting gem, so nothing fancy.  This does not use
# rake install since we need --conservative --minimal-deps in order to not install duplicate gems.
#
Dir["#{gem_home}/bundler/gems/*"].each do |gempath|
  matches = File.basename(gempath).match(/.*-[A-Fa-f0-9]{12}/)
  next unless matches

  gem_name = File.basename(Dir["#{gempath}/*.gemspec"].first, ".gemspec")
  # FIXME: should strip any valid ruby platform off of the gem_name if it matches

  next unless gem_name

  # FIXME: should omit the gem which is in the current directory and not hard code chef
  next if %w{chef chef-universal-mingw-ucrt proxifier}.include?(gem_name)

  next if gem_name.match?(/ruby.shadow/) && (RUBY_PLATFORM.include?("aix") || RUBY_PLATFORM =~ /mswin|mingw|windows/)

  puts "re-installing #{gem_name}..."

  Dir.chdir(gempath) do
    system("gem build #{gem_name}.gemspec") or raise "gem build failed"
    # On AIX (Ruby 3.0.3), git-sourced gems often declare required_ruby_version >= 3.1.0.
    # Without --ignore-dependencies, gem install falls back to rubygems.org and installs
    # the wrong gem version with different dependency constraints (e.g. rest-client on
    # rubygems.org requires http-accept >= 1.7.0, < 2.0 instead of ~> 2.1.0).
    # Use --ignore-dependencies on AIX since all deps are already installed by bundle install.
    # Ohai's dependencies are already bundled; resolving them again on SLES 12
    # installs an incompatible ffi and produces conflicting AppBundler pins.
    skip_dependencies = RUBY_PLATFORM.include?("aix") || (gem_name == "ohai" && sles_12?)
    install_flags = skip_dependencies ? "--ignore-dependencies --no-document" : "--conservative --minimal-deps --no-document"
    system("gem install #{gem_name}*.gem #{install_flags}") or raise "gem install failed"
  end
end

def patch_ssl_env_hack(ssl_env_hack)
  # the constant SSL_ENV_CACERT_PATCH is a proxy for whether the SSL_CERT_FILE environment variable
  # will be set by the ssl_env_hack.rb file.  This is used to ensure that the CA bundle
  # is set correctly in omnibus installations of Chef Infra Client if the user is using certs/cacert.pem
  # instead of cert.pem. Because we're reinstalling openssl gem for 3.x versions, we need to ensure that
  # openssl.rb requires ssl_env_hack.rb, which will set the SSL_CERT_FILE environment variable
  ssl_env_hack_patch = <<-PATCH
  SSL_ENV_CACERT_PATCH=true unless defined?(SSL_ENV_CACERT_PATCH)
  PATCH

  File.open(ssl_env_hack, "r+") do |f|
    unpatched_ssl_env_hack_rb = f.read
    if unpatched_ssl_env_hack_rb =~ /SSL_ENV_CACERT_PATCH/
      puts "skipping #{ssl_env_hack} as it already has SSL_ENV_CACERT_PATCH"
      next
    end

    f.rewind
    f.write(ssl_env_hack_patch)
    f.write(unpatched_ssl_env_hack_rb)
  end
  puts "patched #{ssl_env_hack} to include SSL_ENV_CACERT_PATCH"
end

def patch_openssl(openssl)
  puts openssl
  File.open(openssl, "r+") do |f|
    unpatched_openssl_rb = f.read
    if unpatched_openssl_rb =~ /require\s+['"]ssl_env_hack['"]/
      puts "skipping #{openssl} as it already has ssl_env_hack"
      next
    end

    f.rewind
    # This is a workaround for the openssl gem not being able to find the CA bundle in omnibus installations
    # and not setting SSL_CERT_FILE if it's not already set.
    f.write("\nrequire 'ssl_env_hack'\n")
    f.write(unpatched_openssl_rb)
  end
  puts "patched #{openssl} to include ssl_env_hack"
end

if RUBY_PLATFORM =~ /mswin|mingw|windows/
  puts "Patching ssl_env_hack.rb to include SSL_ENV_CACERT_PATCH"

  # ssl_env_hack.rb in chef is superseded by foundation copy in omnibus,
  # but patch it if it doesn't have SSL_ENV_CACERT_PATCH defined.
  $:.each do |lib|
    puts "checking for ssl_env_hack in #{lib}"
    Dir["#{lib}/**/ssl_env_hack.rb"].each do |ssl_env_hack|
      puts "found #{ssl_env_hack}"
      patch_ssl_env_hack(ssl_env_hack)
      File.readlines(ssl_env_hack).each do |line|
        puts line
      end
    end
  end

  puts "Found openssl.rb files in the following gem paths:"
  Dir["#{gem_home}/**/openssl-*/lib/openssl.rb"].each do |openssl|
    patch_openssl(openssl)
  end

  puts "Patch openssl.rb in the load path as well"
  $:.each do |lib|
    openssl_rb = File.join(lib, "openssl.rb")
    patch_openssl(openssl_rb) if File.exist?(openssl_rb)
  end

  puts "Including openssl"
  require "openssl"
  puts "::SSL_ENV_CACERT_PATCH is #{defined?(::SSL_ENV_CACERT_PATCH) ? "defined" : "not defined"}"
end

default_gem_list = {
  resolv: "0.2.1",
  uri: "0.12.4",
  zlib: "2.1.1",
  erb: "2.2.3",
}

# On AIX, the omnibus toolchain/foundation ships Ruby 3.0.3.  Replacing the
# default resolv gem with a newer version (0.7.x) causes
# "undefined method 'request' for nil:NilClass" in RubyGems' HTTP client
# because the newer resolv changes internal APIs that RubyGems 3.0 expects.
# Skip the default-gem replacement on AIX to keep the default gems intact.
unless RUBY_PLATFORM.include?("aix")
  default_gem_list.each do |gem_name, version|
    # Handle resolv gem conflict with default gem
    puts "Checking #{gem_name} gem installation..."
    gem_info = `gem info #{gem_name}`

    if gem_info.include?("default):") && gem_info.match?(/#{gem_name} \([0-9., ]*#{version}[0-9., ]*\)/)
      # Extract the default gem path
      default_path = gem_info.match(/default\): (.+)$/)[1]

      if default_path
        gemspec_path = File.join(default_path.strip, "specifications", "default", "#{gem_name}-#{version}.gemspec")

        if File.exist?(gemspec_path)
          puts "Removing default #{gem_name} gemspec: #{gemspec_path}"
          File.delete(gemspec_path)
        end
      end

      puts "Installing #{gem_name} gem..."
      system("gem install #{gem_name}") or raise "gem install #{gem_name} failed" # NOSONAR
      puts "#{gem_name} gem installed successfully"
    end
  end
end
