# PowerShell 7; only the XML library, pinned to Computerhof v18.3.0.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$vendor = Join-Path $root 'vendor/ZUGFeRD-csharp-maintained'
$commit = (Get-Content -Raw (Join-Path $PSScriptRoot 'Computerhof.version')).Trim()
if ($commit -notmatch '^[a-f0-9]{40}$') { throw 'Computerhof.version must contain a full Git SHA.' }
if (-not (Test-Path (Join-Path $vendor '.git'))) {
    if (Test-Path $vendor) { throw 'Vendor directory already exists without Git.' }
    New-Item -ItemType Directory -Force (Split-Path $vendor -Parent) | Out-Null
    & git init $vendor
    if ($LASTEXITCODE) { throw 'git init failed' }
    & git -C $vendor remote add origin https://github.com/Computerhof/ZUGFeRD-csharp-maintained.git
    if ($LASTEXITCODE) { throw 'git remote failed' }
}
# Git for Windows: allow long upstream documentation paths before checkout.
if ($IsWindows) {
    & git -C $vendor config --local core.longpaths true
    if ($LASTEXITCODE) { throw 'Setting Computerhof core.longpaths failed' }
}
& git -C $vendor fetch --depth 1 origin $commit
if ($LASTEXITCODE) { throw 'Pinned Computerhof fetch failed' }
& git -C $vendor checkout --detach --force $commit
if ($LASTEXITCODE) { throw 'Pinned Computerhof checkout failed' }
$actual = (& git -C $vendor rev-parse HEAD).Trim()
if ($LASTEXITCODE -or $actual -ne $commit) { throw 'Unexpected Computerhof commit' }
$path = Join-Path $vendor 'ZUGFeRD/ZUGFeRD.csproj'
$content = [IO.File]::ReadAllText($path)
if ($content -notmatch '<TargetFrameworks>[^<]+</TargetFrameworks>') { throw 'Unexpected upstream project file' }
$content = [regex]::Replace($content, '<TargetFrameworks>[^<]+</TargetFrameworks>', '<TargetFrameworks>net48;net8.0</TargetFrameworks>')
$content = $content.Replace('<GeneratePackageOnBuild>true</GeneratePackageOnBuild>', '<GeneratePackageOnBuild>false</GeneratePackageOnBuild>')
$content = $content.Replace('<Project Sdk="Microsoft.NET.Sdk">', '<Project Sdk="Microsoft.NET.Sdk"><!-- DlpXRechnung: limited to net48/net8.0, packaging disabled. -->')
[IO.File]::WriteAllText($path, $content, [Text.UTF8Encoding]::new($false))
[IO.File]::WriteAllText((Join-Path $PSScriptRoot 'VendorCommit.txt'), $actual, [Text.UTF8Encoding]::new($false))
