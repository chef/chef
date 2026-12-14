param(
    # The test type ot be run (unit, integration or functional)
    [Parameter(Position=0)][String]$TestType
)

. { Invoke-WebRequest -useb https://omnitruck.chef.io/install.ps1 } | Invoke-Expression; install -channel "stable" -project "chef-foundation" -v $env:CHEF_FOUNDATION_VERSION

$env:Path = 'C:\Program Files\Git\mingw64\bin;C:\Program Files\Git\usr\bin;C:\Windows\system32;C:\Windows;C:\Windows\System32\Wbem;C:\Windows\System32\WindowsPowerShell\v1.0\;C:\Windows\System32\OpenSSH\;C:\ProgramData\chocolatey\bin;C:\Program Files (x86)\Windows Kits\8.1\Windows Performance Toolkit\;C:\Program Files\Git\cmd;C:\Users\ContainerAdministrator\AppData\Local\Microsoft\WindowsApps;C:\opscode\chef\bin;C:\opscode\chef\embedded\bin'

if ($TestType -eq 'Functional') {
    winrm quickconfig -q
}

Write-Output "--- Checking the Chocolatey version"
$installed_version = Get-ItemProperty "${env:ChocolateyInstall}/choco.exe" | select-object -expandproperty versioninfo| select-object -expandproperty productversion
if(-not ($installed_version -match ('^2'))){
    Write-Output "--- Now Upgrading Choco"
    try {
        choco feature enable -n=allowGlobalConfirmation
        choco upgrade chocolatey
    }
    catch {
        Write-Output "Upgrade Failed"
        Write-Output $_
        <#Do this if a terminating exception happens#>
    }

}

Write-Output "--- Running Chef bundle install"
bundle install --jobs=3 --retry=3

Write-Output "--- EXPERIMENT overlay chef-powershell Ruby files from shim PR 450"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$overlayGemDir = (bundle exec ruby -e "puts Gem.loaded_specs['chef-powershell'].full_gem_path").Trim()
$overlayDest = Join-Path $overlayGemDir "lib/chef-powershell"
foreach ($f in "powershell.rb", "pwsh.rb") {
    Invoke-WebRequest -UseBasicParsing "https://raw.githubusercontent.com/chef/chef-powershell-shim/e3863c41f8d21050515ae42c7978aa3657d2d3fd/chef-powershell/lib/chef-powershell/$f" -OutFile (Join-Path $overlayDest $f)
}
if (-not (Select-String -Path (Join-Path $overlayDest "powershell.rb") -Pattern "load_wrapper" -Quiet)) { throw "overlay not applied" }
Write-Output "overlay applied to $overlayDest"

# making sure we find the dlls from chef powershell
$powershell_gem_lib = gem which chef-powershell | Select-Object -First 1
$powershell_gem_path = Split-Path $powershell_gem_lib | Split-Path
$env:RUBY_DLL_PATH = "$powershell_gem_path/bin/ruby_bin_folder/$env:PROCESSOR_ARCHITECTURE"

switch ($TestType) {
    "Unit"          {[string[]]$RakeTest = 'spec:unit','component_specs'; break}
    "Integration"   {[string[]]$RakeTest = "spec:integration"; break}
    "Functional"    {[string[]]$RakeTest = "spec:functional"; break}
    default         {throw "TestType $TestType not valid"}
}

foreach($test in $RakeTest) {
    Write-Output "--- Chef $test run"
    bundle exec rake $test
    if (-not $?) { throw "Chef $test tests failed" }
}
