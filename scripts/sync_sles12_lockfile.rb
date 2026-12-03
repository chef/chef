#!/usr/bin/env ruby
# frozen_string_literal: true

REPO_ROOT = File.expand_path("..", __dir__)
lock_path = File.join(REPO_ROOT, "Gemfile.lock")
version = File.read(File.join(REPO_ROOT, "VERSION")).strip
content = File.read(lock_path)

ffi_specs = content.scan(/^    ffi \(\d+\.\d+\.\d+\)$/)
abort "Expected one generic ffi spec in Gemfile.lock, found #{ffi_specs.length}" unless ffi_specs.length == 1

expected_content = content.sub(/^    ffi \(\d+\.\d+\.\d+\)$/, "    ffi (1.16.3)")
content.sub!(/^    ffi \(\d+\.\d+\.\d+\)$/, "    ffi (1.16.3)")

%w{chef chef-bin chef-config chef-utils}.each do |gem_name|
  content.gsub!(/(\b#{Regexp.escape(gem_name)} \((?:= )?)#{Regexp.escape(version)}(\))/) do
    match = Regexp.last_match
    "#{match[1]}<%= version %>#{match[2]}"
  end
end

unless content.gsub("<%= version %>", version) == expected_content
  abort "SLES lock must only change generic ffi from Gemfile.lock"
end

File.write(File.join(REPO_ROOT, "Gemfile-sles12.lock.erb"), content)
puts "Gemfile-sles12.lock.erb updated from Gemfile.lock."
