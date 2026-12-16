param (
    [Parameter()]
    [string]$PackageIdentifier = $(throw "Usage: test.ps1 [test_pkg_ident] e.g. test.ps1 ci/user-windows/1.0.0/20190812103929")
)

# some of the functional tests require that winrm be configured
winrm quickconfig -quiet

$chef_gem_root = (hab pkg exec $PackageIdentifier gem.cmd which chef | Split-Path | Split-Path)

# Check if we're in the installed gem directory and need to find the source directory
if ($chef_gem_root -match "vendor\\gems\\chef-") {
    # Try common source locations
    $Root = (Get-Location).Drive.Root
    $sources = @($pwd, $env:HAB_CACHE_SRC_PATH, $Root + "workdir")
    foreach ($src in $sources | Where-Object { $_ -and (Test-Path "$_\spec") }) {
        $chef_gem_root = $src
        break
    }
}

try {
    Push-Location $chef_gem_root
    $env:PATH = "C:\hab\bin;$env:PATH"

    # Put chef's GEM_PATH in the machine environment so that the windows service
    # tests will be able to consume the win32-service gem
    $pkgEnv = hab pkg env $PackageIdentifier
    $gemPath = $pkgEnv | Where-Object { $_.StartsWith("`$env:GEM_PATH=") }
    SETX GEM_PATH $($gemPath.Split("=")[1]) /m

    hab pkg binlink --force $PackageIdentifier

    # [System.Environment]::SetEnvironmentVariable("HAB_TEST", "true", "Machine")
    # [System.Environment]::SetEnvironmentVariable("HAB_TEST", "true", "User")
    $env:HAB_TEST="true"

    # Run all three suites so every result is visible, but remember failures:
    # the script's exit code would otherwise be that of the last suite only.
    $failed_suites = @()
    foreach ($suite in "unit", "functional", "integration") {
        # Documentation format names each example, so a run that dies mid-suite shows where.
        $format = if ($suite -eq "integration") { "documentation" } else { "progress" }
        hab pkg exec $PackageIdentifier rspec -f $format --profile -- "./spec/$suite"
        $suite_passed = $?
        $exit_code = $LASTEXITCODE
        if (-not $suite_passed) {
            Write-Host "--- :x: FAILED: $suite specs (rspec exit code $exit_code)"
            $failed_suites += $suite
        }
    }
} finally {
    Pop-Location
}

if ($failed_suites.Count -gt 0) {
    Write-Host "--- :fire: Spec suites that failed: $($failed_suites -join ', ')"
    exit 1
}
