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

require "spec_helper"
require "open3"

describe "Linux Habitat plan", :unix_only do
  it "sets the Chef certificate path when Ruby already supplies SSL_CERT_FILE" do
    plan = File.expand_path("../../../habitat/plan.sh", __dir__)
    fixture = <<~'BASH'
      set -e
      pkg_prefix=/hab/pkgs/chef/chef-infra-client
      ssl_cert_file=/ruby/cacert.pem
      push_runtime_env() { :; }
      pkg_path_for() { printf /hab/pkgs/core/cacerts; }
      set_runtime_env() {
        local force=false
        if [ "$1" = "-f" ]; then force=true; shift; fi
        if [ "$1" = "SSL_CERT_FILE" ]; then
          if [ -n "$ssl_cert_file" ] && [ "$force" = false ]; then
            echo "SSL_CERT_FILE already set" >&2
            return 1
          fi
          ssl_cert_file="$2"
        fi
      }
      source "$1"
      do_setup_environment
      printf '%s\n' "$ssl_cert_file"
    BASH

    stdout, stderr, status = Open3.capture3("bash", "-c", fixture, "bash", plan)
    expect(status.success?).to be(true), stderr
    expect(stdout).to eq("/hab/pkgs/core/cacerts/ssl/cert.pem\n")
  end
end
