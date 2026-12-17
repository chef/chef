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

function Write-MemoryStatus([string]$label) {
    $os = Get-CimInstance Win32_OperatingSystem
    Write-Host ("[memory] {0}: {1:N0} MB free of {2:N0} MB physical, {3:N0} MB free of {4:N0} MB virtual" -f $label,
        ($os.FreePhysicalMemory / 1KB), ($os.TotalVisibleMemorySize / 1KB),
        ($os.FreeVirtualMemory / 1KB), ($os.TotalVirtualMemorySize / 1KB))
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
        Write-MemoryStatus "before $suite specs"
        $suite_start = Get-Date
        hab pkg exec $PackageIdentifier rspec -f $format --profile -- "./spec/$suite"
        $suite_passed = $?
        $exit_code = $LASTEXITCODE
        Write-MemoryStatus "after $suite specs"
        if (-not $suite_passed) {
            Write-Host "--- :x: FAILED: $suite specs (rspec exit code $exit_code)"
            # Exit codes of 0xC0000000 (3221225472) and above are Windows fatal errors: the process died
            # and rspec printed no failure summary.
            $unsigned_code = [uint32]([int64]$exit_code -band 4294967295L)
            if ($unsigned_code -ge 3221225472) {
                Write-Host ("ruby crashed with Windows status 0x{0:X8} (no rspec summary was printed); the last example above is where it died" -f $unsigned_code)
                Write-Host "Application event log entries since the $suite specs started:"
                Get-WinEvent -FilterHashtable @{ LogName = "Application"; StartTime = $suite_start } -MaxEvents 10 -ErrorAction SilentlyContinue |
                    Where-Object { $_.ProviderName -in "Application Error", "Windows Error Reporting" } |
                    ForEach-Object { Write-Host $_.Message }
            }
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
