require "spec_helper"

describe "openssl checks" do
  let(:openssl_version_minimum) do
    if macos?
      "1.1.1m"
    else
      "3.5.8"
    end
  end

  %w{version library_version}.each do |method|
    # macOS just picks up its own for some reason, maybe it circumvents a build step
    example "check #{method}", not_supported_on_macos: true, openssl_version_check: true do
      actual_version = OpenSSL.const_get("OPENSSL_#{method.upcase}")
      expect(actual_version).to match(/\AOpenSSL \d+\.\d+\.\d+/)
      expect(Gem::Version.new(actual_version.split[1])).to be >= Gem::Version.new(openssl_version_minimum)
    end
  end
end
