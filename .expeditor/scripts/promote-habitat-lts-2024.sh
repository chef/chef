#!/bin/bash
set -euo pipefail

version="${EXPEDITOR_VERSION:?EXPEDITOR_VERSION must be set}"
builder_url="${HAB_BLDR_URL:-https://bldr.habitat.sh}"
targets=(x86_64-linux x86_64-windows)
idents=()

for target in "${targets[@]}"; do
  ident="$(curl --fail --silent --show-error \
    "${builder_url}/v1/depot/channels/chef/stable/pkgs/chef-infra-client/${version}/latest?target=${target}" |
    jq -er --arg version "$version" \
      '.ident | select(.origin == "chef" and .name == "chef-infra-client" and .version == $version and (.release | type == "string" and length > 0)) | [.origin, .name, .version, .release] | join("/")')"
  idents+=("$ident")
done

export HAB_AUTH_TOKEN
HAB_AUTH_TOKEN="$(vault kv get -field auth_token account/static/habitat/chef-ci)"

for i in "${!targets[@]}"; do
  echo "Promoting ${idents[$i]} for ${targets[$i]} to LTS-2024"
  hab pkg promote "${idents[$i]}" LTS-2024 "${targets[$i]}"
done
