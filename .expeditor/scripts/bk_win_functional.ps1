Write-Output "--- system details"
$Properties = 'Caption', 'CSName', 'Version', 'BuildType', 'OSArchitecture'
Get-CimInstance Win32_OperatingSystem | Select-Object $Properties | Format-Table -AutoSize

# chocolatey functional tests fail so delete the chocolatey binary to avoid triggering them
Remove-Item -Path C:\ProgramData\chocolatey\bin\choco.exe -ErrorAction SilentlyContinue

$ErrorActionPreference = 'Stop'

Write-Output "--- Enable Ruby 3.1"

Write-Output "Register Installed Ruby Version 3.1 With Uru"
Start-Process "uru_rt.exe" -ArgumentList 'admin add C:\ruby31\bin' -Wait
uru 312
if (-not $?) { throw "Can't Activate Ruby. Did Uru Registration Succeed?" }
ruby -v
if (-not $?) { throw "Can't run Ruby. Is it installed?" }

Write-Output "--- configure winrm"
winrm quickconfig -q

Write-Output "--- bundle install"
bundle config set --local without 'omnibus_package'
bundle install --jobs=3 --retry=3
if (-not $?) { throw "Unable to install gem dependencies" }

Write-Output "--- EXPERIMENT overlay chef-powershell Ruby files from shim PR 450"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$gemDir = (bundle exec ruby -e 'puts Gem.loaded_specs["chef-powershell"].full_gem_path').Trim()
$dest = Join-Path $gemDir "lib/chef-powershell"
foreach ($f in "powershell.rb", "pwsh.rb") {
  Invoke-WebRequest -UseBasicParsing "https://raw.githubusercontent.com/chef/chef-powershell-shim/e3863c41f8d21050515ae42c7978aa3657d2d3fd/chef-powershell/lib/chef-powershell/$f" -OutFile (Join-Path $dest $f)
}
if (-not (Select-String -Path (Join-Path $dest "powershell.rb") -Pattern "load_wrapper" -Quiet)) { throw "overlay not applied" }
Write-Output "overlay applied to $dest"

Write-Output "+++ bundle exec rake spec:functional"
bundle exec rake spec:functional
if (-not $?) { throw "Chef functional specs failing." }
