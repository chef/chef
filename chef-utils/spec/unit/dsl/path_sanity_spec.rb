# frozen_string_literal: true
#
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

RSpec.describe ChefUtils::DSL::DefaultPaths do
  class DefaultPathsTestClass
    include ChefUtils::DSL::DefaultPaths
  end

  before do
    allow(Gem).to receive(:bindir).and_return("/opt/ruby/bin/bundle")
    allow(RbConfig::CONFIG).to receive(:[]).with("bindir").and_return("/opt/ruby/bin")
  end

  context "on unix" do
    before do
      allow(ChefUtils).to receive(:windows?).and_return(false)
    end

    let(:test_instance) { DefaultPathsTestClass.new }

    it "works with no path" do
      env = {}
      expect(test_instance.default_paths(env)).to eql("#{Gem.bindir}:#{RbConfig::CONFIG["bindir"]}:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin")
    end

    it "works with nil path" do
      env = { "PATH" => nil }
      expect(test_instance.default_paths(env)).to eql("#{Gem.bindir}:#{RbConfig::CONFIG["bindir"]}:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin")
    end

    it "works with empty path" do
      env = { "PATH" => "" }
      expect(test_instance.default_paths(env)).to eql("#{Gem.bindir}:#{RbConfig::CONFIG["bindir"]}:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin")
    end

    it "appends the default_paths to the end of the path, preserving any that already exist, in the same order" do
      env = { "PATH" => "/bin:/opt/app/bin:/sbin" }
      expect(test_instance.default_paths(env)).to eql("#{Gem.bindir}:#{RbConfig::CONFIG["bindir"]}:/bin:/opt/app/bin:/sbin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin")
    end
  end

  context "on windows" do
    before do
      allow(ChefUtils).to receive(:windows?).and_return(true)
      # Simulate SystemRoot as set by Windows itself (always present)
      stub_const("ENV", ENV.to_hash.merge("SystemRoot" => 'C:\Windows'))
    end

    let(:test_instance) { DefaultPathsTestClass.new }

    # Chef 19 (Habitat-based) strips Windows system dirs from PATH; they must be restored.
    let(:win_sys_dirs) { 'C:\Windows\System32;C:\Windows;C:\Windows\System32\Wbem' }
    let(:win_powershell_dir) { 'C:\Windows\System32\WindowsPowerShell\v1.0' }

    it "works with no path" do
      env = {}
      expect(test_instance.default_paths(env)).to eql("#{Gem.bindir};#{RbConfig::CONFIG["bindir"]};#{win_sys_dirs};#{win_powershell_dir}")
    end

    it "works with nil path" do
      env = { "PATH" => nil }
      expect(test_instance.default_paths(env)).to eql("#{Gem.bindir};#{RbConfig::CONFIG["bindir"]};#{win_sys_dirs};#{win_powershell_dir}")
    end

    it "works with empty path" do
      env = { "PATH" => "" }
      expect(test_instance.default_paths(env)).to eql("#{Gem.bindir};#{RbConfig::CONFIG["bindir"]};#{win_sys_dirs};#{win_powershell_dir}")
    end

    it "prepends gem/ruby bindirs and appends missing system dirs to an existing path" do
      # Simulate a realistic Habitat-stripped PATH that already has System32
      env = { "PATH" => 'C:\Windows\System32;C:\Windows;C:\Windows\System32\Wbem;C:\Windows\System32\WindowsPowerShell\v1.0\\' }
      expect(test_instance.default_paths(env)).to eql(
        "#{Gem.bindir};#{RbConfig::CONFIG["bindir"]};C:\\Windows\\System32;C:\\Windows;C:\\Windows\\System32\\Wbem;C:\\Windows\\System32\\WindowsPowerShell\\v1.0\\"
      )
    end

    it "moves system dirs ahead of the Habitat MSYS bin dir so an unqualified cmd resolves to cmd.exe" do
      msys = 'C:\hab\pkgs\core\ruby3_4-plus-devkit\3.4.10\20260723071501/msys64/usr/bin'
      env = { "PATH" => "#{msys};c:\\windows\\system32\\;C:\\Windows;C:\\Windows\\System32\\Wbem;C:\\tools" }
      expect(test_instance.default_paths(env)).to eql(
        "#{Gem.bindir};#{RbConfig::CONFIG["bindir"]};#{win_sys_dirs};#{msys};C:\\tools;#{win_powershell_dir}"
      )
    end

    it "appends Windows PowerShell after existing PATH entries" do
      env = { "PATH" => 'C:\hab\pkgs\chef\bin;C:\tools' }
      path_entries = test_instance.default_paths(env).split(";")

      expect(path_entries.last).to eq(win_powershell_dir)
      expect(path_entries.index('C:\hab\pkgs\chef\bin')).to be < path_entries.index(win_powershell_dir)
    end

    it "does not duplicate Windows PowerShell when an equivalent path is already present" do
      env = { "PATH" => 'C:/WINDOWS/System32/WindowsPowerShell/v1.0/;C:\hab\pkgs\chef\bin' }
      path_keys = test_instance.default_paths(env).split(";").map do |path|
        path.tr("/", "\\").sub(/\\+\z/, "").downcase
      end

      expect(path_keys.count('c:\windows\system32\windowspowershell\v1.0')).to eq(1)
    end

    it "falls back to C:\\Windows when SystemRoot is not set" do
      stub_const("ENV", ENV.to_hash.tap { |env| env.delete("SystemRoot") })
      env = { "PATH" => "" }

      expect(test_instance.default_paths(env).split(";").last).to eq('C:\Windows\System32\WindowsPowerShell\v1.0')
    end

    it "does not duplicate system dirs already present in PATH" do
      env = { "PATH" => "#{Gem.bindir};C:\\Windows\\System32;C:\\Windows;C:\\Windows\\System32\\Wbem" }
      path_entries = test_instance.default_paths(env).split(";")
      expect(path_entries.count('C:\Windows\System32')).to eq(1)
      expect(path_entries.count('C:\Windows')).to eq(1)
      expect(path_entries.count('C:\Windows\System32\Wbem')).to eq(1)
    end
  end
end
