#
# Author:: Seth Chisamore (<schisamo@chef.io>)
# Copyright:: Copyright (c) 2009-2026 Progress Software Corporation and/or its subsidiaries or affiliates. All Rights Reserved.
# License:: Apache License, Version 2.0
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
#

require "spec_helper"

class DefaultPathsTestHarness
  include Chef::Mixin::DefaultPaths
end

describe Chef::Mixin::DefaultPaths do

  before do
    @default_paths = DefaultPathsTestHarness.new
  end

  describe "when enforcing default paths" do
    before do
      Chef::Config[:enforce_default_paths] = true
      @ruby_bindir = "/some/ruby/bin"
      @gem_bindir = "/some/gem/bin"
      allow(Gem).to receive(:bindir).and_return(@gem_bindir)
      allow(RbConfig::CONFIG).to receive(:[]).with("bindir").and_return(@ruby_bindir)
      allow(ChefUtils).to receive(:windows?).and_return(false)
    end

    it "adds all useful PATHs even if environment is an empty hash" do
      env = {}
      @default_paths.enforce_default_paths(env)
      expect(env["PATH"]).to eq("#{@gem_bindir}:#{@ruby_bindir}:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin")
    end

    it "adds all useful PATHs that are not yet in PATH to PATH" do
      env = { "PATH" => "" }
      @default_paths.enforce_default_paths(env)
      expect(env["PATH"]).to eq("#{@gem_bindir}:#{@ruby_bindir}:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin")
    end

    it "does not re-add paths that already exist in PATH" do
      env = { "PATH" => "/usr/bin:/sbin:/bin" }
      @default_paths.enforce_default_paths(env)
      expect(env["PATH"]).to eq("#{@gem_bindir}:#{@ruby_bindir}:/usr/bin:/sbin:/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin")
    end

    it "creates path with utf-8 encoding" do
      env = { "PATH" => "/usr/bin:/sbin:/bin:/b#{0x81.chr}t".force_encoding("ISO-8859-1") }
      @default_paths.enforce_default_paths(env)
      expect(env["PATH"].encoding.to_s).to eq("UTF-8")
    end

    it "adds the current executing Ruby's bindir and Gem bindir to the PATH" do
      env = { "PATH" => "" }
      @default_paths.enforce_default_paths(env)
      expect(env["PATH"]).to eq("#{@gem_bindir}:#{@ruby_bindir}:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin")
    end

    it "does not create entries for Ruby/Gem bindirs if they exist in PATH" do
      ruby_bindir = "/usr/bin"
      gem_bindir = "/yo/gabba/gabba"
      allow(Gem).to receive(:bindir).and_return(gem_bindir)
      allow(RbConfig::CONFIG).to receive(:[]).with("bindir").and_return(ruby_bindir)
      env = { "PATH" => gem_bindir }
      @default_paths.enforce_default_paths(env)
      expect(env["PATH"]).to eq("/usr/bin:/yo/gabba/gabba:/usr/local/sbin:/usr/local/bin:/usr/sbin:/sbin:/bin")
    end

    it "builds a valid windows path" do
      ruby_bindir = 'C:\ruby\bin'
      gem_bindir = 'C:\gems\bin'
      allow(Gem).to receive(:bindir).and_return(gem_bindir)
      allow(RbConfig::CONFIG).to receive(:[]).with("bindir").and_return(ruby_bindir)
      allow(ChefUtils).to receive(:windows?).and_return(true)
      stub_const("ENV", ENV.to_hash.merge("SystemRoot" => 'C:\Windows'))
      env = { "PATH" => "C:\\mr\\softie;C:\\Windows\\System32" }
      @default_paths.enforce_default_paths(env)
      expect(env["PATH"]).to eq(
        "#{gem_bindir};#{ruby_bindir};C:\\Windows\\System32;C:\\Windows;C:\\Windows\\System32\\Wbem;C:\\mr\\softie;C:\\Windows\\System32\\WindowsPowerShell\\v1.0"
      )
    end

    context "on Windows with Habitat-based packaging (Chef 19+)" do
      let(:ruby_bindir) { 'C:\hab\pkgs\ruby\bin' }
      let(:gem_bindir)  { 'C:\hab\pkgs\gem\bin' }

      before do
        allow(Gem).to receive(:bindir).and_return(gem_bindir)
        allow(RbConfig::CONFIG).to receive(:[]).with("bindir").and_return(ruby_bindir)
        allow(ChefUtils).to receive(:windows?).and_return(true)
        # Simulate SystemRoot as set by Windows (present even after Habitat PATH overwrite)
        stub_const("ENV", ENV.to_hash.merge("SystemRoot" => 'C:\Windows'))
      end

      it "injects Windows system directories when Habitat has stripped them from PATH" do
        # PATH only contains Habitat bin dirs (no System32, no Windows root)
        env = { "PATH" => 'C:\hab\pkgs\ruby\bin;C:\hab\pkgs\gem\bin' }
        @default_paths.enforce_default_paths(env)
        expect(env["PATH"]).to include('C:\Windows\System32')
        expect(env["PATH"]).to include('C:\Windows')
        expect(env["PATH"]).to include('C:\Windows\System32\Wbem')
      end

      it "does not add duplicate Windows system directories when already present" do
        env = { "PATH" => 'C:\hab\pkgs\ruby\bin;C:\Windows\System32;C:\Windows;C:\Windows\System32\Wbem' }
        @default_paths.enforce_default_paths(env)
        path_entries = env["PATH"].split(";")
        expect(path_entries.count('C:\Windows\System32')).to eq(1)
        expect(path_entries.count('C:\Windows')).to eq(1)
        expect(path_entries.count('C:\Windows\System32\Wbem')).to eq(1)
      end

      it "respects a custom SystemRoot environment variable" do
        stub_const("ENV", ENV.to_hash.merge("SystemRoot" => 'D:\WinOS'))
        env = { "PATH" => 'C:\hab\pkgs\ruby\bin' }
        @default_paths.enforce_default_paths(env)
        expect(env["PATH"]).to include('D:\WinOS\System32')
        expect(env["PATH"]).to include('D:\WinOS')
        expect(env["PATH"]).to include('D:\WinOS\System32\Wbem')
        expect(env["PATH"]).to include('D:\WinOS\System32\WindowsPowerShell\v1.0')
      end

      it "appends Windows PowerShell after existing Habitat paths" do
        env = { "PATH" => 'C:\hab\pkgs\ruby\bin;C:\hab\pkgs\custom\bin' }
        @default_paths.enforce_default_paths(env)
        path_entries = env["PATH"].split(";")

        expect(path_entries.last).to eq('C:\Windows\System32\WindowsPowerShell\v1.0')
        expect(path_entries.index('C:\hab\pkgs\custom\bin')).to be < path_entries.index(path_entries.last)
      end

      it "does not duplicate Windows PowerShell when it already exists in PATH" do
        env = { "PATH" => 'C:\hab\pkgs\ruby\bin;C:/WINDOWS/System32/WindowsPowerShell/v1.0/' }
        @default_paths.enforce_default_paths(env)
        path_keys = env["PATH"].split(";").map { |path| path.tr("/", "\\").sub(/\\+\z/, "").downcase }

        expect(path_keys.count('c:\windows\system32\windowspowershell\v1.0')).to eq(1)
      end

      it "falls back to C:\\Windows if SystemRoot is not set" do
        stub_const("ENV", ENV.to_hash.tap { |h| h.delete("SystemRoot") })
        env = { "PATH" => 'C:\hab\pkgs\ruby\bin' }
        @default_paths.enforce_default_paths(env)
        expect(env["PATH"]).to include('C:\Windows\System32')
        expect(env["PATH"]).to include('C:\Windows\System32\WindowsPowerShell\v1.0')
      end
    end
  end
end
