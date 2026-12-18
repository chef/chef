set -eo pipefail

if [[ -z "${BUILDKITE_BUILD_CREATOR_TEAMS:-}" ]]
then
  echo "- block: Build & Test Omnibus Packages"
  echo "  prompt: Continue to run omnibus package build and tests for applicable platforms?"
else
  echo "- wait: ~"
fi

# In validate/adhoc only, keep testing the platforms whose builder succeeded when another
# builder fails. Testers depend on their own builder, so they are skipped if it failed.
# validate/release keeps the strict wait so nothing is tested or promoted after a failure.
adhoc_continue=false
if [[ "${BUILDKITE_PIPELINE_SLUG:-}" == "chef-chef-chef-18-validate-adhoc" ]]; then
  adhoc_continue=true
fi

FILTER="${OMNIBUS_FILTER:=*}"
# Split the filter into an array by commas
IFS=',' read -ra FILTER_PATTERNS <<< "$FILTER"

# array of all container platforms in the format test-platform:build-platform
container_platforms=("centos-8:centos-8" "centos-8-arm:centos-8-arm" "sles-15-arm:sles-15-arm" "sles-15:sles-15" "rhel-9:rhel-9" "rhel-9-arm:rhel-9-arm" "rhel-10:rhel-10" "rhel-10-arm:rhel-10-arm" "debian-10:debian-9" "debian-11:debian-9" "ubuntu-1804:ubuntu-1604" "ubuntu-2004:ubuntu-1604" "ubuntu-2204:ubuntu-1604" "ubuntu-2404:ubuntu-2404" "ubuntu-1804-arm:ubuntu-1804-arm" "ubuntu-2004-arm:ubuntu-2004-arm" "ubuntu-2204-arm:ubuntu-2204-arm" "ubuntu-2404-arm:ubuntu-2404-arm" "windows-2019:windows-2019" "rocky-8:rocky-8" "rocky-9:rocky-9" "amazon-2023:amazon-2023" "amazon-2023-arm:amazon-2023-arm")

# add rest of windows platforms to tests, if not on chef-oss org
if [[ $BUILDKITE_ORGANIZATION_SLUG != "chef-oss" ]]
then
  container_platforms=( "${container_platforms[@]}" "windows-2016:windows-2019" "windows-2022:windows-2019" "windows-2025:windows-2019" "windows-10:windows-2019" "windows-11:windows-2019" )
fi

# array of all esoteric platforms in the format test-platform:build-platform
esoteric_platforms=(
  "aix-7.1-powerpc:aix-7.1-powerpc" "aix-7.2-powerpc:aix-7.1-powerpc" "aix-7.3-powerpc:aix-7.1-powerpc"
  # Re-enable after native EL 8 and SLES 15 s390x builders are provisioned: CHEF-45690.
  # "el-8-s390x:el-8-s390x" "sles-15-s390x:sles-15-s390x"
  "freebsd-13-amd64:freebsd-13-amd64" "mac_os_x-13-arm64:mac_os_x-13-arm64" "mac_os_x-14-arm64:mac_os_x-13-arm64" "solaris2-5.11-i386:solaris2-5.11-i386" "solaris2-5.11-sparc:solaris2-5.11-sparc" "sles-12-x86_64:sles-12-x86_64"
)

omnibus_build_platforms=()
omnibus_test_platforms=()

# build build array and test array based on filter
for platform in ${container_platforms[@]}; do
    platform_name=${platform%:*}
    match_found=false

    # Check against each filter pattern
    for pattern in "${FILTER_PATTERNS[@]}"; do
        if [[ "$platform_name" == $pattern ]]; then
            match_found=true
            break
        fi
    done

    if $match_found; then
        omnibus_build_platforms[${#omnibus_build_platforms[@]}]=${platform#*:}
        omnibus_test_platforms[${#omnibus_test_platforms[@]}]=$platform
    fi
done

# remove duplicates from build array
if [[ ! -z "${omnibus_build_platforms:-}" ]]
then
  omnibus_build_platforms=($(printf "%s\n" "${omnibus_build_platforms[@]}" | sort -u | tr '\n' ' '))
fi

## add esoteric platforms in chef/chef-canary
if [[ $BUILDKITE_ORGANIZATION_SLUG != "chef-oss" ]]
then
  esoteric_build_platforms=()
  esoteric_test_platforms=()

  # build build array and test array based on filter
  for platform in ${esoteric_platforms[@]}; do
    platform_name=${platform%:*}
    match_found=false

    # Check against each filter pattern
    for pattern in "${FILTER_PATTERNS[@]}"; do
        if [[ "$platform_name" == $pattern ]]; then
            match_found=true
            break
        fi
    done

    if $match_found; then
        esoteric_build_platforms[${#esoteric_build_platforms[@]}]=${platform#*:}
        esoteric_test_platforms[${#esoteric_test_platforms[@]}]=$platform
    fi
  done

  # remove duplicates from build array
  # using shell parameter expansion this checks to make sure the esoteric_build_platforms array isn't empty if OMNIBUS_FILTER is only container platforms
  # prevents esoteric_build_platforms unbound variable error
  if [[ ! -z "${esoteric_build_platforms:-}" ]]
  then
    esoteric_build_platforms=($(printf "%s\n" "${esoteric_build_platforms[@]}" | sort -u | tr '\n' ' '))
  fi
fi

# using shell parameter expansion this checks to make sure the omnibus_build_platforms array isn't empty if OMNIBUS_FILTER is only esoteric platforms
# prevents omnibus_build_platforms unbound variable error
if [[ ! -z "${omnibus_build_platforms:-}" ]]
then
  for platform in ${omnibus_build_platforms[@]}; do
    if [[ $platform != *"windows"* ]]; then
      if [[ $platform == *"arm"* ]]; then
        echo "- label: \":hammer_and_wrench::docker::muscle: $platform\""
      else
        echo "- label: \":hammer_and_wrench::docker: $platform\""
      fi
      echo "  retry:"
      echo "    automatic:"
      echo "      limit: 1"
      echo "  key: build-$platform"
      echo "  agents:"
      if [[ $platform == *"arm"* ]]; then
        echo "    queue: docker-linux-arm64"
      else
        echo "    queue: default-privileged"
      fi
      echo "  plugins:"
      echo "  - docker#v3.5.0:"
      echo "      image: chefes/omnibus-toolchain-$platform:$OMNIBUS_TOOLCHAIN_VERSION" | sed 's/-arm//'
      echo "      privileged: true"
      echo "      propagate-environment: true"
      echo "      environment:"
      echo "        - ARTIFACTORY_PASSWORD"
      echo "        - GITHUB_TOKEN"
      echo "        - ARTIFACTORY_API_KEY"
      echo "        - RPM_SIGNING_KEY"
      echo "        - CHEF_FOUNDATION_VERSION"
      echo "        - AWS_S3_ACCESS_KEY"
      echo "        - AWS_S3_SECRET_KEY"
      echo "        - AWS_REGION"
      echo "  commands:"
      echo "    - ./.expeditor/scripts/omnibus_chef_build.sh"
      echo "  timeout_in_minutes: 60"
    else
      echo "- label: \":hammer_and_wrench::windows: $platform\""
      echo "  retry:"
      echo "    automatic:"
      echo "      limit: 1"
      echo "  key: build-$platform"
      echo "  agents:"
      echo "    queue: default-$platform-privileged"
      echo "  plugins:"
      echo "  - docker#v3.5.0:"
      echo "      image: chefes/omnibus-toolchain-$platform:$OMNIBUS_TOOLCHAIN_VERSION"
      echo "      shell:"
      echo "      - powershell"
      echo "      - \"-Command\""
      echo "      propagate-environment: true"
      echo "      environment:"
      echo "        - CHEF_FOUNDATION_VERSION"
      echo "        - BUILDKITE_AGENT_ACCESS_TOKEN"
      echo "        - GITHUB_TOKEN"
      echo "        - ARTIFACTORY_PASSWORD"
      echo "        - ARTIFACTORY_API_KEY"
      echo "        - AWS_ACCESS_KEY_ID"
      echo "        - AWS_SECRET_ACCESS_KEY"
      echo "        - AWS_SESSION_TOKEN"
      echo "        - AWS_S3_ACCESS_KEY"
      echo "        - AWS_S3_SECRET_KEY"
      echo "        - AWS_REGION"
      echo "        - AKEYLESS_ACCESS_ID"
      echo "        - OMNIBUS_DS_PATH"
      echo "        - OMNIBUS_AZURE_KEY_VAULT_URL"
      echo "        - OMNIBUS_AZURE_CERT_NAME"
      echo "      volumes:"
      echo '        - "c:\\buildkite-agent:c:\\buildkite-agent"'
      echo "  commands:"
      echo "    - ./.expeditor/scripts/omnibus_chef_build.ps1"
      echo "  timeout_in_minutes: 120"
    fi
  done
fi

if [[ $BUILDKITE_ORGANIZATION_SLUG != "chef-oss" ]] && [[ ! -z "${esoteric_build_platforms:-}" ]]
then

  for platform in ${esoteric_build_platforms[@]}; do
    # replace . with _ in build key
    build_key=$(echo $platform | tr . _)
    # AIX build agents are Linux jump boxes that SSH to remote AIX machines via
    # an SSH proxy.  The 'installp' command only exists on the remote AIX machine,
    # NOT on the Linux jump box, so a standalone cleanup step cannot run
    # 'installp -C' directly.
    #
    # However, this placeholder step still serves a critical scheduling purpose:
    # Buildkite dispatches jobs in FIFO order (oldest-idle agent first).  The
    # pipeline-upload step runs on agent A, leaving agent B idle longer.  Without
    # this step, both A and B are immediately eligible for the build step and FIFO
    # gives it to B.  If B's AIX machine has dirty installp state, the build fails.
    # By inserting this placeholder step (which runs quickly on A), agent A becomes
    # idle AFTER the placeholder finishes.  When the build step then goes to B (FIFO
    # picks B as the longest-idle agent), B fails fast (~6 min) on the dirty machine.
    # At retry time, A has been idle for ~6 minutes while B just finished, so FIFO
    # assigns the retry to A — whose remote AIX machine is clean — and the build
    # succeeds.
    #
    # To fix the dirty AIX machine permanently, someone with SSH access to the
    # remote AIX host needs to run: sudo /usr/sbin/installp -C
    if [[ $platform == *"aix"* ]]; then
      echo "- key: cleanup-build-$build_key"
      echo "  label: ':broom: AIX build slot timing ($platform)'"
      echo "  command: 'echo \"Scheduling placeholder: cannot run installp -C on Linux jump box\"'"
      echo "  soft_fail: true"
      echo "  agents:"
      echo "    queue: omnibus-$platform"
    fi
    echo "- env:"
    if [ $platform == "el-7-ppc64" ] || [ $platform == "el-7-ppc64le" ]
    then
      echo "    OMNIBUS_FIPS_MODE: true"
    else
      echo "    OMNIBUS_FIPS_MODE: false"
    fi
    echo "    IGNORE_CACHE: true"
    # AIX omnibus-toolchain ships Ruby 3.0.3; Gemfile.aix uses public repos
    # and pins gems to versions compatible with Ruby 3.0 and xlC_r.
    if [[ $platform == *"aix"* ]]; then
      echo "    BUNDLE_GEMFILE: Gemfile.aix"
    fi
    echo "  key: build-$build_key"
    echo "  label: \":hammer_and_wrench: $platform\""
    # AIX build step waits for the timing placeholder to ensure FIFO retry
    # scheduling lands on the clean agent (see comment above placeholder step).
    if [[ $platform == *"aix"* ]]; then
      echo "  depends_on: cleanup-build-$build_key"
    fi
    echo "  retry:"
    echo "    automatic:"
    # For AIX: the first run typically lands on a dirty machine (dirty installp
    # state on the remote AIX host).  The retry lands on a different agent whose
    # AIX machine is clean, so always allow at least 2 retries.
    if [[ $platform == *"aix"* ]]; then
      echo "      limit: 2"
    else
      echo "      limit: 1"
    fi
    # AIX omnibus builds take longer due to slower xlC_r compilation; use 180 min
    # to match the timeout already set for AIX test steps.
    if [[ $platform == *"aix"* ]]; then
      echo "  timeout_in_minutes: 180"
    else
      echo "  timeout_in_minutes: 120"
    fi
    echo "  agents:"
    echo "    queue: omnibus-$platform"
    if [[ $platform == mac_os_x* ]]
    then
      echo "    omnibus: builder"
      echo "    omnibus-toolchain: \"*\""
    fi
    # AIX ships an older omnibus toolchain with Ruby 3.0; 3.2.38 is the only
    # chef-foundation with AIX artifacts and lives in stable, not current.
    if [[ $platform == *"aix"* ]]; then
      cf_version="3.2.38"
    else
      cf_version="$CHEF_FOUNDATION_VERSION"
    fi
    echo "  plugins:"
    echo "  - chef/omnibus#v0.2.110:"
    echo "      build: chef"
    echo "      chef-foundation-version: $cf_version"
    echo "      config: omnibus/omnibus.rb"
    echo "      install-dir: \"/opt/chef\""
    if [ "$build_key" == "mac_os_x-13-arm64" ] || [ "$build_key" == "mac_os_x-14-arm64" ]; then
        echo "      remote-host: buildkite-omnibus-$platform"
    fi
    echo "      omnibus-pipeline-definition-path: \".expeditor/release.omnibus.yml\""
    # if [ $build_key == "mac_os_x-11-arm64" ]
    # then
    #   echo "  concurrency: 2"
    #   echo "  concurrency_group: omnibus-$build_key/build/chef"
    # fi
  done

  if  [[ " ${esoteric_build_platforms[*]} " =~ "mac_os_x" ]]
  then
    echo "- key: notarize-macos"
    echo "  label: \":lock_with_ink_pen: Notarize macOS Packages\""
    echo "  agents:"
    [[ $platform == *"arm"* ]] && echo "    queue: omnibus-mac_os_x-12-arm64" || echo "    queue: omnibus-mac_os_x-12-x86_64" || echo "    queue: omnibus-mac_os_x-13-arm64" || echo "    queue: omnibus-mac_os_x-14-arm64"
    echo "  plugins:"
    echo "  - chef/omnibus#v0.2.110:"
    echo "      config: omnibus/omnibus.rb"
    [[ $platform == *"arm"* ]] && echo "      remote-host: buildkite-omnibus-mac_os_x-12-arm64" || echo "      remote-host: buildkite-omnibus-mac_os_x-12-x86_64" || echo "      remote-host: buildkite-omnibus-mac_os_x-13-arm64" || echo "      remote-host: buildkite-omnibus-mac_os_x-14-arm64"
    echo "      notarize-macos-package: chef"
    echo "      omnibus-pipeline-definition-path: \".expeditor/release.omnibus.yml\""
    echo "  depends_on:"
    for platform in ${esoteric_build_platforms[@]}; do
      if [[ $platform =~ mac_os_x ]]
      then
        echo "  - build-$(echo $platform | tr . _)"
      fi
    done
  fi
fi

if [[ $BUILDKITE_PIPELINE_SLUG == "chef-chef-chef-18-validate-release" ]]
then
  echo "- wait: ~"
  echo "- key: create-build-record"
  echo "  label: \":artifactory: Create Build Record\""
  echo "  plugins:"
  echo "  - chef/omnibus#v0.2.110:"
  echo "      create-build-record: chef"
fi

echo "- wait: ~"
if [[ $adhoc_continue == true ]]; then
  echo "  continue_on_failure: true"
fi

# using shell parameter expansion this checks to make sure the omnibus_test_platforms array isn't empty if OMNIBUS_FILTER is only esoteric platforms
# prevents omnibus_test_platforms unbound variable error
if [[ ! -z "${omnibus_test_platforms:-}" ]]
then
  for platform in ${omnibus_test_platforms[@]}; do
    if [[ $platform != *"windows"* ]]; then
      echo "- env:"
      echo "    OMNIBUS_BUILDER_KEY: build-${platform#*:}"
      if [[ $platform == *"arm"* ]]; then
        echo "  label: \":mag::docker::muscle: ${platform%:*}\""
      else
        echo "  label: \":mag::docker: ${platform%:*}\""
      fi
      echo "  key: test-${platform%:*}"
      if [[ $adhoc_continue == true ]]; then
        echo "  depends_on: build-${platform#*:}"
      fi
      echo "  retry:"
      echo "    automatic:"
      echo "      limit: 1"
      echo "  agents:"
      if [[ $platform == *"arm"* ]]; then
        echo "    queue: docker-linux-arm64"
      else
        echo "    queue: default-privileged"
      fi
      echo "  plugins:"
      echo "  - docker#v3.5.0:"
      echo "      image: chefes/omnibus-toolchain-${platform%:*}:$OMNIBUS_TOOLCHAIN_VERSION" | sed 's/-arm//'
      echo "      privileged: true"
      echo "      propagate-environment: true"
      echo "  commands:"
      echo "    - ./.expeditor/scripts/download_built_omnibus_pkgs.sh"
      echo "    - omnibus/omnibus-test.sh"
      echo "  timeout_in_minutes: 60"
    else
      echo "- env:"
      echo "    OMNIBUS_BUILDER_KEY: build-${platform#*:}"
      echo "  label: \":mag::windows: ${platform%:*}\""
      echo "  key: test-${platform%:*}"
      if [[ $adhoc_continue == true ]]; then
        echo "  depends_on: build-${platform#*:}"
      fi
      echo "  retry:"
      echo "    automatic:"
      echo "      limit: 1"
      echo "  agents:"
      if [[ $BUILDKITE_ORGANIZATION_SLUG == "chef-oss" ]]
      then
        echo "    queue: default-${platform%:*}-privileged"
      else
        echo "    queue: omnibus-${platform%:*}-x86_64"
      fi
      echo "  commands:"
      echo "    - ./.expeditor/scripts/download_built_omnibus_pkgs.ps1"
      echo "    - ./omnibus/omnibus-test.ps1"
      echo "  timeout_in_minutes: 120"
    fi
  done
fi

# using shell parameter expansion this checks to make sure the esoteric_test_platforms array isn't empty if OMNIBUS_FILTER is only container platforms
# prevents esoteric_test_platforms unbound variable error
if [[ $BUILDKITE_ORGANIZATION_SLUG != "chef-oss" ]] && [[ ! -z "${esoteric_test_platforms:-}" ]]
then

  for platform in ${esoteric_test_platforms[@]}; do
    build_key=$(echo ${platform#*:} | tr . _)
    test_key=$(echo ${platform%:*} | tr . _)
    # AIX: same FIFO scheduling rationale as the build step placeholder above.
    # The placeholder runs on agent A; the test step goes to B (oldest idle);
    # the retry lands on A if B's AIX machine fails.
    if [[ $platform == *"aix"* ]]; then
      echo "- key: cleanup-test-$test_key"
      echo "  label: ':broom: AIX test slot timing (${platform%:*})'"
      echo "  command: 'echo \"Scheduling placeholder: cannot run installp -C on Linux jump box\"'"
      echo "  soft_fail: true"
      echo "  agents:"
      echo "    queue: omnibus-${platform%:*}"
    fi
    echo "- env:"
    if [ $build_key == "el-7-ppc64" ] || [ $build_key == "el-7-ppc64le" ]
    then
      echo "    OMNIBUS_FIPS_MODE: true"
    else
      echo "    OMNIBUS_FIPS_MODE: false"
    fi
    echo "    OMNIBUS_BUILDER_KEY: build-${build_key}"
    echo "  key: test-${test_key}"
    echo "  label: \":mag: ${platform%:*}\""
    # AIX test step waits for the timing placeholder and the build step.
    if [[ $platform == *"aix"* ]]; then
      echo "  depends_on:"
      echo "    - cleanup-test-$test_key"
      echo "    - build-$build_key"
    elif [[ $adhoc_continue == true && $build_key == mac_os_x* ]]; then
      # depends_on bypasses the wait, so also wait for notarization of the macOS package.
      echo "  depends_on:"
      echo "    - build-$build_key"
      echo "    - notarize-macos"
    elif [[ $adhoc_continue == true ]]; then
      echo "  depends_on: build-$build_key"
    fi
    echo "  retry:"
    echo "    automatic:"
    if [[ $platform == *"aix"* ]]; then
      echo "      limit: 2"
    else
      echo "      limit: 1"
    fi
    if [[ $platform == *"aix"* ]]; then
      echo "  timeout_in_minutes: 180"
    else
      echo "  timeout_in_minutes: 90"
    fi
    echo "  agents:"
    echo "    queue: omnibus-${platform%:*}"
    if [ $build_key == "mac_os_x-13-arm64" ] || [ $build_key == "mac_os_x-14-arm64" ]
    then
      echo "    omnibus: tester"
      echo "    omnibus-toolchain: \"*\""
    fi
    echo "  plugins:"
    echo "  - chef/omnibus#v0.2.110:"
    echo "      test: chef"
    echo "      test-path: omnibus/omnibus-test.sh"
    echo "      install-dir: \"/opt/chef\""
    if [[ ${platform%:*} == mac_os_x* ]]
    then
      echo "      remote-host: buildkite-omnibus-${platform%:*}"
    fi
    # if [ $test_key == "mac_os_x-11-arm64" ] || [ $test_key == "mac_os_x-12-arm64" ]
    # then
    #   echo "  concurrency: 2"
    #   echo "  concurrency_group: omnibus-$test_key/test/chef"
    # fi
    if [ $test_key == "freebsd-13-amd64" ]
    then
      echo "  soft_fail: true"
    fi
  done
fi

if [[ $BUILDKITE_PIPELINE_SLUG == "chef-chef-chef-18-validate-release" ]]
then
  echo "- wait: ~"
  echo "- key: promote"
  echo "  label: \":artifactory: Promote to Current\""
  echo "  plugins:"
  echo "  - chef/omnibus#v0.2.110:"
  echo "      promote: chef"
fi