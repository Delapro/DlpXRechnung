#requires -Version 7.0
[CmdletBinding()]
param(
    [ValidatePattern('^\d+\.\d+\.\d+$')][string]$Version = '1.0.2',
    [string]$ResultsRoot = 'TestResults/ILRepack'
)
$ErrorActionPreference = 'Stop'
if (-not $IsWindows) { throw 'ILRepack NET48 runtime diagnostic requires Windows.' }
$root = Split-Path $PSScriptRoot -Parent
Push-Location $root
try {
    $results = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ResultsRoot)
    if (Test-Path -LiteralPath $results) { throw 'Diagnostic results directory already exists. Choose a new -ResultsRoot.' }
    $evidence = Join-Path $results 'evidence'
    [IO.Directory]::CreateDirectory($evidence) | Out-Null
    $temp = Join-Path ([IO.Path]::GetTempPath()) ('dlp-ilrepack-' + [guid]::NewGuid().ToString('N'))
    [IO.Directory]::CreateDirectory($temp) | Out-Null
    try {
        $toolVersion = (Get-Content -Raw build/ILRepack.version).Trim()
        if ($toolVersion -notmatch '^\d+\.\d+\.\d+$') { throw 'Invalid ILRepack.version' }
        $baseline = Join-Path $evidence 'baseline/net48'
        $merged = Join-Path $evidence 'merged/net48'
        # Prepare the pinned upstream and license texts exactly as in the normal build.
        # Do not publish to or overwrite the normal dist directory.
        & ./Build.ps1 -Framework net48 -Version $Version -SkipTests -SkipDistribution
        $baselineExe = (Resolve-Path 'src/bin/Release/net48/DlpXRechnung.exe').Path
        $baselineHash = (Get-FileHash -LiteralPath $baselineExe -Algorithm SHA256).Hash
        $baselineSize = (Get-Item -LiteralPath $baselineExe).Length
        & ./Tests/SmokeTest.ps1 -Framework net48 -Binary $baselineExe -Results $baseline -Version $Version -ExpectedNotices 'build/GeneratedNotices.txt'

        # Compile from the identical source, excluding only the private DLL resources/resolver.
        # The project references and upstream project are unchanged. Use a fresh output directory.
        $stage = Join-Path $temp 'unmerged'
        & dotnet build src/DlpXRechnung.csproj -c Release -f net48 --no-restore -t:Rebuild -o $stage "-p:DlpVersion=$Version" '-p:DlpUseEmbeddedDependencies=false'
        if ($LASTEXITCODE) { throw 'Unmerged NET48 build failed' }
        $primary = Join-Path $stage 'DlpXRechnung.exe'
        if (-not (Test-Path -LiteralPath $primary -PathType Leaf)) { throw 'Unmerged executable missing' }
        $dlls = @(Get-ChildItem -LiteralPath $stage -File -Filter '*.dll' | Sort-Object Name)
        if ($dlls.Count -eq 0) { throw 'No copy-local managed dependencies found' }
        $nested = @(Get-ChildItem -LiteralPath $stage -File -Recurse -Filter '*.dll' | Where-Object { $_.DirectoryName -ne $stage })
        if ($nested.Count) { throw 'Nested DLLs/satellite resources require explicit packaging review' }
        $assemblyNames = @($dlls | ForEach-Object { [Reflection.AssemblyName]::GetAssemblyName($_.FullName).Name })
        if (@($assemblyNames | Sort-Object -Unique).Count -ne $assemblyNames.Count) { throw 'Duplicate dependency assembly names' }
        $inputs = @($dlls | ForEach-Object { [ordered]@{ File=$_.Name; SHA256=(Get-FileHash -LiteralPath $_.FullName).Hash; Assembly=[Reflection.AssemblyName]::GetAssemblyName($_.FullName).FullName } })

        # ILRepack is a development-only .NET tool, pinned and installed in a temporary directory.
        $tools = Join-Path $temp 'tools'
        & dotnet tool install dotnet-ilrepack --tool-path $tools --version $toolVersion --configfile NuGet.Config --allow-roll-forward
        if ($LASTEXITCODE) { throw 'ILRepack tool installation failed' }
        $repack = Join-Path $tools 'ilrepack.exe'
        if (-not (Test-Path -LiteralPath $repack -PathType Leaf)) { throw 'ILRepack tool executable missing' }
        $refDir = Join-Path ${env:ProgramFiles(x86)} 'Reference Assemblies/Microsoft/Framework/.NETFramework/v4.8'
        if (-not (Test-Path -LiteralPath (Join-Path $refDir 'mscorlib.dll'))) {
            # SDK fallback when the developer pack is provided by NuGet.
            $assets = Get-Content -Raw src/obj/project.assets.json | ConvertFrom-Json
            $entry = $assets.libraries.PSObject.Properties | Where-Object Name -Like 'Microsoft.NETFramework.ReferenceAssemblies.net48/*' | Select-Object -First 1
            if ($entry) {
                foreach ($folder in $assets.packageFolders.PSObject.Properties.Name) {
                    $candidate = Join-Path (Join-Path $folder $entry.Value.path) 'build/.NETFramework/v4.8'
                    if (Test-Path -LiteralPath (Join-Path $candidate 'mscorlib.dll')) { $refDir = $candidate; break }
                }
            }
        }
        if (-not (Test-Path -LiteralPath (Join-Path $refDir 'mscorlib.dll'))) { throw 'NET48 reference assemblies not found' }
        $outputDir = Join-Path $temp 'merged'
        [IO.Directory]::CreateDirectory($outputDir) | Out-Null
        $output = Join-Path $outputDir 'DlpXRechnung.exe'
        $mergeArgs = @("/out:$output", '/target:exe', "/targetplatform:v4,$refDir", "/lib:$refDir", "/lib:$stage", "/log:$(Join-Path $evidence 'ilrepack.log')")
        $facades = Join-Path $refDir 'Facades'
        if (Test-Path -LiteralPath $facades) { $mergeArgs += "/lib:$facades" }
        $mergeArgs += @($primary) + @($dlls.FullName)
        # Keep standard ILRepack behavior (no obfuscation or duplicate suppression overrides).
        & $repack @mergeArgs
        if ($LASTEXITCODE) { throw 'ILRepack merge failed' }
        if (-not (Test-Path -LiteralPath $output -PathType Leaf)) { throw 'Merged executable missing' }

        # Inspect the PE metadata without executing it: merged libraries must not remain external
        # references, and the original embedded dependency mechanism must not remain active.
        $stream = [IO.File]::OpenRead($output)
        $pe = [Reflection.PortableExecutable.PEReader]::new($stream)
        try {
            $md = [Reflection.Metadata.PEReaderExtensions]::GetMetadataReader($pe)
            $refs = @($md.AssemblyReferences | ForEach-Object { $md.GetString($md.GetAssemblyReference($_).Name) })
            $resources = @($md.ManifestResources | ForEach-Object { $md.GetString($md.GetManifestResource($_).Name) })
            $methods = @($md.MethodDefinitions | ForEach-Object { $md.GetString($md.GetMethodDefinition($_).Name) })
            foreach ($name in $assemblyNames) {
                if ($name -in $refs) { throw "Merged assembly remains an external reference: $name" }
            }
            if (@($resources | Where-Object { $_ -like 'Dlp.Dep.*' }).Count -or 'ResolveEmbeddedAssembly' -in $methods) { throw 'Legacy embedded dependency mechanism still present' }
            foreach ($name in @('Dlp.License.Project','Dlp.License.Notice','Dlp.License.ThirdParty')) {
                if (@($resources | Where-Object { $_ -ceq $name }).Count -ne 1) { throw "Missing or duplicate license resource: $name" }
            }
        } finally { $pe.Dispose(); $stream.Dispose() }

        # SmokeTest copies just the EXE into an empty working directory and checks all CLI,
        # XML and license-export cases; no companion DLLs/config files are copied.
        & ./Tests/SmokeTest.ps1 -Framework net48 -Binary $output -Results $merged -Version $Version -ExpectedNotices 'build/GeneratedNotices.txt'
        & ./Tests/TestCompareResults.ps1
        & ./Tests/CompareResults.ps1 -Left $baseline -Right $merged
        $report = [ordered]@{
            Packaging='ILRepack diagnostic (not a release)'; Version=$Version; Framework='net48'; ILRepack=$toolVersion
            ComputerhofCommit=(Get-Content -Raw build/VendorCommit.txt).Trim()
            Baseline=@{ SHA256=$baselineHash; Bytes=$baselineSize }
            Merged=@{ SHA256=(Get-FileHash -LiteralPath $output).Hash; Bytes=(Get-Item -LiteralPath $output).Length }
            MergedInputs=$inputs; ExternalAssemblyReferences=$refs; LicenseResourcesVerified=$true
            SmokeTests='passed'; SemanticComparison='passed'
        }
        $report | ConvertTo-Json -Depth 8 | Set-Content -Encoding utf8 (Join-Path $evidence 'merge-report.json')
        # The candidate is retained locally for review only, not uploaded or published by CI.
        $candidateDir = Join-Path $results 'candidate'
        [IO.Directory]::CreateDirectory($candidateDir) | Out-Null
        Copy-Item -LiteralPath $output -Destination (Join-Path $candidateDir 'DlpXRechnung.exe')
        Write-Host 'ILRepack functional comparison passed. Official validation and security review are separate.'
    } finally { Remove-Item -LiteralPath $temp -Recurse -Force }
} finally { Pop-Location }
