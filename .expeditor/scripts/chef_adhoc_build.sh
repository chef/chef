#!/usr/bin/env bash

set -euo pipefail

error() {
  echo -e "\nERROR: $1\n" >&2
  exit 1
}

hab_target="${1:-x86_64-linux}"

# ensure minimum viable habitat is installed
./.expeditor/scripts/install-hab.sh "$hab_target"

export HAB_ORIGIN='chef'
export PLAN='chef-infra-client'
export CHEF_LICENSE="accept-no-persist"
export HAB_LICENSE="accept-no-persist"
export HAB_NONINTERACTIVE="true"
export HAB_BLDR_CHANNEL="base-20261130"
export HAB_STUDIO_SECRET_HAB_REFRESH_CHANNEL="base-20261130"
export HAB_STUDIO_SECRET_HAB_FALLBACK_CHANNEL="base-2025"

echo "--- :key: Downloading origin keys"
hab origin key download "$HAB_ORIGIN"
hab origin key download "$HAB_ORIGIN" --secret

echo "--- Building Chef Infra Client package"
hab pkg build . --refresh-channel base-20261130 || error 'unable to build'

git config --global --add safe.directory /workdir

project_root="$(git rev-parse --show-toplevel)"
source "${project_root}/results/last_build.env" || error 'unable to determine details about this build'

echo "--- :package: Uploading package"
cd "${project_root}/results"
buildkite-agent artifact upload "$pkg_artifact" || error 'unable to upload package'

case "$hab_target" in
  "aarch64-linux")
    meta_key="INFRA_HAB_ARTIFACT_LINUX_AARCH64"
    ;;
  "x86_64-linux")
    meta_key="INFRA_HAB_ARTIFACT_LINUX"
    ;;
  "aarch64-darwin")
    meta_key="INFRA_HAB_ARTIFACT_DARWIN_ARM64"
    ;;
esac

echo "--- Setting ${meta_key} metadata for buildkite agent"
echo "setting ${meta_key} to $pkg_artifact"
buildkite-agent meta-data set "$meta_key" "$pkg_artifact"
