# Copyright:: Copyright (c) Chef Software, Inc.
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

require 'spec_helper'
require 'json'
require 'open3'
require 'socket'
require 'tmpdir'

describe 'Habitat LTS promotion' do
  let(:script) { File.expand_path('../../../.expeditor/scripts/promote-habitat-lts-2024.sh', __dir__) }
  let(:targets) { %w(x86_64-linux x86_64-windows) }

  def run_promotion(missing_target: nil)
    Dir.mktmpdir do |dir|
      log = File.join(dir, 'promotions')
      File.write(File.join(dir, 'vault'), "#!/bin/sh\nprintf test-token\n")
      File.write(File.join(dir, 'hab'), "#!/bin/sh\nprintf '%s\\n' \"$*\" >> \"$PROMOTION_LOG\"\n")
      File.chmod(0755, File.join(dir, 'vault'), File.join(dir, 'hab'))

      server = TCPServer.new('127.0.0.1', 0)
      paths = []
      thread = Thread.new do
        loop do
          client = server.accept
          path = client.gets.split[1]
          paths << path
          while (line = client.gets) && line != "\r\n"
          end
          target = path.split('target=').last
          if target == missing_target
            client.write("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
          else
            body = { ident: { origin: 'chef', name: 'chef-infra-client', version: '18.1.2', release: '20240101000000' } }.to_json
            client.write("HTTP/1.1 200 OK\r\nContent-Length: #{body.bytesize}\r\nConnection: close\r\n\r\n#{body}")
          end
          client.close
        end
      rescue IOError, Errno::EBADF
        nil
      end

      env = {
        'PATH' => "#{dir}:#{ENV.fetch('PATH')}",
        'EXPEDITOR_VERSION' => '18.1.2',
        'HAB_BLDR_URL' => "http://127.0.0.1:#{server.addr[1]}",
        'PROMOTION_LOG' => log,
      }
      stdout, stderr, status = Open3.capture3(env, 'bash', script)
      [paths, File.exist?(log) ? File.readlines(log, chomp: true) : [], stdout, stderr, status]
    ensure
      server&.close
      thread&.join
    end
  end

  it 'promotes the stable package for each configured target' do
    paths, promotions, _, _, status = run_promotion

    expect(status.success?).to be true
    expect(paths).to eq(targets.map { |target| "/v1/depot/channels/chef/stable/pkgs/chef-infra-client/18.1.2/latest?target=#{target}" })
    expect(promotions).to eq(targets.map { |target| "pkg promote chef/chef-infra-client/18.1.2/20240101000000 LTS-2024 #{target}" })
  end

  it 'does not promote anything when a stable target is missing' do
    _, promotions, _, _, status = run_promotion(missing_target: 'x86_64-windows')

    expect(status.success?).to be false
    expect(promotions).to be_empty
  end
end
