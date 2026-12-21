#requires -Version 7.0
param([ValidateSet('net48','net11.0')][string]$Framework = $(if ($IsWindows) {'net48'} else {'net11.0'}),
      [ValidateSet('Debug','Release')][string]$Configuration = 'Release',
      [ValidatePattern('^\d+\.\d+\.\d+$')][string]$Version = '1.0.2', [switch]$SkipTests)
$ErrorActionPreference = 'Stop'
if ($Framework -eq 'net48' -and -not $IsWindows) { throw 'NET48 runtime tests require Windows.' }
Push-Location $PSScriptRoot
$packagingTemp = $null
try {
    & ./build/Prepare-Vendor.ps1
    $project = 'src/DlpXRechnung.csproj'
    & dotnet restore $project --configfile NuGet.Config
    if ($LASTEXITCODE) { throw 'Restore failed' }
    $notices = [Collections.Generic.List[string]]::new()
    $notices.Add([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'THIRD-PARTY-NOTICES.txt')))
    $notices.Add('Upstream commit: ' + (Get-Content -Raw build/VendorCommit.txt))
    $vendor = 'vendor/ZUGFeRD-csharp-maintained'
    if (-not (Test-Path -LiteralPath "$vendor/LICENSE.txt" -PathType Leaf)) { throw 'Computerhof LICENSE.txt missing' }
    foreach ($dir in @($vendor, "$vendor/ZUGFeRD")) {
        foreach ($file in (Get-ChildItem -LiteralPath $dir -File | Where-Object Name -Match '^(LICENSE|LICENCE|NOTICE|THIRD[-_ ]?PARTY[-_ ]?NOTICES)(\.|$)')) {
            $notices.Add("`n===== $($file.Name) =====`n" + [IO.File]::ReadAllText($file.FullName))
        }
    }
    $assets = Get-Content -Raw src/obj/project.assets.json | ConvertFrom-Json
    foreach ($entry in $assets.libraries.PSObject.Properties) {
        if ($entry.Value.type -ne 'package') { continue }
        $packagePath = $null
        foreach ($folder in $assets.packageFolders.PSObject.Properties.Name) {
            $candidate = Join-Path $folder $entry.Value.path
            if (Test-Path -LiteralPath $candidate) { $packagePath = $candidate; break }
        }
        if (-not $packagePath) { throw "Missing NuGet package $($entry.Name)" }
        $notices.Add("`n===== $($entry.Name) =====")
        $nuspec = Get-ChildItem -LiteralPath $packagePath -Filter '*.nuspec' | Select-Object -First 1
        if ($nuspec) {
            [xml]$spec = Get-Content -Raw -LiteralPath $nuspec.FullName
            $meta = $spec.package.metadata
            $notices.Add("Authors: $($meta.authors); Copyright: $($meta.copyright); License: $($meta.license); URL: $($meta.licenseUrl)")
        }
        foreach ($file in (Get-ChildItem -LiteralPath $packagePath -File -Recurse | Where-Object { $_.Name -match '^(LICENSE|LICENCE|NOTICE|THIRD[-_ ]?PARTY[-_ ]?NOTICES)(\.|$)' -and $_.Length -lt 500000 })) {
            $notices.Add([IO.File]::ReadAllText($file.FullName))
        }
    }
    [IO.File]::WriteAllLines((Join-Path $PSScriptRoot 'build/GeneratedNotices.txt'), $notices, [Text.UTF8Encoding]::new($false))
    # Version is applied to our project only through the project-local DlpVersion property.
    if ($Framework -eq 'net48') {
        # Fresh staging prevents stale resources and copy-local DLLs from prior builds.
        $packagingTemp = Join-Path ([IO.Path]::GetTempPath()) ('dlp-ilrepack-' + [guid]::NewGuid().ToString('N'))
        [IO.Directory]::CreateDirectory($packagingTemp) | Out-Null
        $stage = Join-Path $packagingTemp 'unmerged'
        & dotnet build $project -c $Configuration -f $Framework --no-restore -t:Rebuild -o $stage "-p:DlpVersion=$Version"
        if ($LASTEXITCODE) { throw 'NET48 build failed' }
        $binary = Join-Path $packagingTemp 'merged/DlpXRechnung.exe'
        & ./build/Merge-Net48.ps1 -InputDirectory $stage -OutputFile $binary -WorkDirectory $packagingTemp
    } else {
        & dotnet build $project -c $Configuration -f $Framework --no-restore "-p:DlpVersion=$Version"
        if ($LASTEXITCODE) { throw 'Build failed' }
        $binary = "src/bin/$Configuration/$Framework/DlpXRechnung.dll"
    }
    if (-not (Test-Path $binary)) { throw 'Missing output binary' }
    if (-not $SkipTests) {
        & ./Tests/SmokeTest.ps1 -Framework $Framework -Binary $binary -Results "TestResults/$Framework" -Version $Version -ExpectedNotices 'build/GeneratedNotices.txt'
    }
    if ($Framework -eq 'net48') {
        New-Item -ItemType Directory -Force dist | Out-Null
        Copy-Item $binary dist/DlpXRechnung.exe -Force
        # dist is generated output; remove only known legacy distribution files.
        foreach ($name in @('LICENSE','NOTICE','THIRD-PARTY-NOTICES.txt')) {
            $old = Join-Path 'dist' $name
            if (Test-Path -LiteralPath $old -PathType Leaf) { Remove-Item -LiteralPath $old -Force }
        }
    }
} finally {
    try {
        if ($packagingTemp -and (Test-Path -LiteralPath $packagingTemp)) {
            Remove-Item -LiteralPath $packagingTemp -Recurse -Force
        }
    } finally { Pop-Location }
}
