#requires -Version 7.0
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$InputDirectory,
    [Parameter(Mandatory)][string]$OutputFile,
    [Parameter(Mandatory)][string]$WorkDirectory
)
$ErrorActionPreference = 'Stop'
if (-not $IsWindows) { throw 'ILRepack NET48 packaging requires Windows.' }
$root = Split-Path $PSScriptRoot -Parent
Push-Location $root
try {
    $stage = (Resolve-Path -LiteralPath $InputDirectory).Path
    $temp = (Resolve-Path -LiteralPath $WorkDirectory).Path
    $output = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputFile)
    if (Test-Path -LiteralPath $output) { throw 'ILRepack output must not already exist.' }
    $evidence = $temp
    $toolVersion = (Get-Content -Raw build/ILRepack.version).Trim()
    if ($toolVersion -notmatch '^\d+\.\d+\.\d+$') { throw 'Invalid ILRepack.version' }
    $primary = Join-Path $stage 'DlpXRechnung.exe'
    if (-not (Test-Path -LiteralPath $primary -PathType Leaf)) { throw 'Unmerged executable missing' }
    $dlls = @(Get-ChildItem -LiteralPath $stage -File -Filter '*.dll' | Sort-Object Name)
    if ($dlls.Count -eq 0) { throw 'No copy-local managed dependencies found' }
    $nested = @(Get-ChildItem -LiteralPath $stage -File -Recurse -Filter '*.dll' | Where-Object { $_.DirectoryName -ne $stage })
    if ($nested.Count) { throw 'Nested DLLs/satellite resources require explicit packaging review' }
    $assemblyNames = @($dlls | ForEach-Object { [Reflection.AssemblyName]::GetAssemblyName($_.FullName).Name })
    if (@($assemblyNames | Sort-Object -Unique).Count -ne $assemblyNames.Count) { throw 'Duplicate dependency assembly names' }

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
    [IO.Directory]::CreateDirectory((Split-Path -Parent $output)) | Out-Null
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
        # Fail closed if a new dependency remains outside the merged executable.
        foreach ($name in $refs) {
            if (-not (Test-Path -LiteralPath (Join-Path $refDir "$name.dll") -PathType Leaf) -and
                -not (Test-Path -LiteralPath (Join-Path $facades "$name.dll") -PathType Leaf)) {
                throw "Unexpected non-framework assembly reference: $name"
            }
        }
        if (@($resources | Where-Object { $_ -like 'Dlp.Dep.*' }).Count -or 'ResolveEmbeddedAssembly' -in $methods) { throw 'Legacy embedded dependency mechanism still present' }
        foreach ($name in @('Dlp.License.Project','Dlp.License.Notice','Dlp.License.ThirdParty')) {
            if (@($resources | Where-Object { $_ -ceq $name }).Count -ne 1) { throw "Missing or duplicate license resource: $name" }
        }
    } finally { $pe.Dispose(); $stream.Dispose() }

    Write-Host "ILRepack ${toolVersion}: metadata checks passed."
    Write-Host "External framework assemblies: $($refs -join ', ')"
    Write-Host "Merged executable: $((Get-Item -LiteralPath $output).Length) bytes; SHA256 $((Get-FileHash -LiteralPath $output -Algorithm SHA256).Hash)"
} finally { Pop-Location }
