#
# Copyright:: Copyright (c) 2026 Progress Software Corporation and/or its subsidiaries or affiliates. All Rights Reserved.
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
require 'chef/target_io'

RSpec.describe 'TargetIO dispatch with global method collisions' do
  before do
    allow(ChefConfig::Config).to receive(:target_mode?).and_return(true)
    allow(Chef).to receive(:run_context).and_return(double(transport_connection: double(os: double(unix?: true))))
  end

  it 'routes IO reads to TrainCompat' do
    with_global_method(:read) do
      expect(TargetIO::TrainCompat::IO).to receive(:read).with('/etc/hosts').and_return('remote')
      expect(TargetIO::IO.read('/etc/hosts')).to eq('remote')
    end
  end

  it 'routes Etc lookups to TrainCompat' do
    with_global_method(:getpwnam) do
      expect(TargetIO::TrainCompat::Etc).to receive(:getpwnam).with('chef').and_return(:remote)
      expect(TargetIO::Etc.getpwnam('chef')).to eq(:remote)
    end
  end

  it 'routes Shadow lookups to TrainCompat' do
    with_global_method(:getspnam) do
      expect(TargetIO::TrainCompat::Shadow::Passwd).to receive(:getspnam).with('chef').and_return(:remote)
      expect(TargetIO::Shadow::Passwd.getspnam('chef')).to eq(:remote)
    end
  end

  def with_global_method(name)
    Object.define_method(name) { |*_args, **_kwargs, &_block| :global_method }
    yield
  ensure
    Object.remove_method(name)
  end
end
