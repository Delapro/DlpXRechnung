#requires -Version 7.4
<#
.SYNOPSIS
    Exportiert den lokalen DlpXRechnung-Repository-Arbeitsstand fuer einen Chat-Wechsel.
.DESCRIPTION
    Liest lokale Git-Informationen und packt aktuelle Arbeitsdateien (tracked
    und nicht ignorierte untracked Dateien) in eine ZIP-Datei ausserhalb des
    Repositorys. Kein Pull, Fetch, Commit, Push, keine Repository-Aenderung.
    Git-Historie, ignorierte untracked Dateien, Geheimnisse nach Namensmustern,
    Build-Verzeichnisse und grosse Dateien werden nicht als Nutzdateien uebernommen.
    Git-Status, Diff-Statistiken und die letzten 50 Commit-Betreffzeilen bleiben
    erhalten. Keine eigens erzeugte Angabe des absoluten Repository-Pfades im ZIP.
    Keine Anonymisierung der Dateiinhalte oder Git-Metadaten. ZIP vor Weitergabe
    auf vertrauliche Inhalte pruefen. Kein atomarer Snapshot.
.PARAMETER RepositoryRoot
    Git-Repository-Wurzel. Standard: Verzeichnis dieses Scripts.
.PARAMETER OutputDirectory
    Ausgabeverzeichnis ausserhalb des Repositorys. Standard: Downloads.
.PARAMETER MaxFileMiB
    Maximale Groesse einer einzelnen Nutzdatei in MiB.
.EXAMPLE
    ./Export-RepositorySnapshot.ps1
.EXAMPLE
    ./Export-RepositorySnapshot.ps1 -RepositoryRoot . -MaxFileMiB 10
#>
[CmdletBinding()]
param(
    [string] $RepositoryRoot = $PSScriptRoot,
    [string] $OutputDirectory = (Join-Path $HOME 'Downloads'),
    [ValidateRange(1, 200)]
    [int] $MaxFileMiB = 25
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$gitExe = (Get-Command git -CommandType Application | Select-Object -First 1).Source
$utf8 = [System.Text.UTF8Encoding]::new($false)
$maxBytes = [long]$MaxFileMiB * 1MB
$name = 'DlpXRechnung'
$comparison = if ($IsWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
$repo = [IO.Path]::TrimEndingDirectorySeparator($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($RepositoryRoot))
$outputDirectory = [IO.Path]::TrimEndingDirectorySeparator($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory))

function Invoke-LocalGit {
    param([string[]] $GitArgs)
    $psi = [Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = $gitExe
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = $utf8
    $psi.StandardErrorEncoding = $utf8
    foreach ($arg in (@('--no-optional-locks', '-C', $repo, '--no-pager', '-c', 'core.fsmonitor=false', '-c', 'core.untrackedCache=false') + $GitArgs)) {
        $psi.ArgumentList.Add($arg)
    }
    $psi.Environment['GIT_TERMINAL_PROMPT'] = '0'
    $psi.Environment['GIT_OPTIONAL_LOCKS'] = '0'
    $psi.Environment['GIT_NO_LAZY_FETCH'] = '1'
    # Avoid inherited repository overrides targeting another worktree/index.
    foreach ($key in @('GIT_DIR', 'GIT_WORK_TREE', 'GIT_INDEX_FILE', 'GIT_COMMON_DIR', 'GIT_PREFIX')) {
        [void]$psi.Environment.Remove($key)
    }
    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $psi
    try {
        if (-not $process.Start()) { throw 'Git konnte nicht gestartet werden.' }
        $outTask = $process.StandardOutput.ReadToEndAsync()
        $errTask = $process.StandardError.ReadToEndAsync()
        $process.WaitForExit()
        $stdout = $outTask.GetAwaiter().GetResult()
        $null = $errTask.GetAwaiter().GetResult()
        if ($process.ExitCode -ne 0) {
            throw ('Git-Fehler bei {0} (Exitcode {1}).' -f $GitArgs[0], $process.ExitCode)
        }
        return $stdout
    }
    finally { $process.Dispose() }
}

function Test-ReparsePath {
    param([string] $Path)
    # Also inspect ancestors of the repository and output directory.
    $current = [IO.Path]::GetFullPath($Path)
    while (-not [string]::IsNullOrEmpty($current)) {
        $item = Get-Item -LiteralPath $current -Force -ErrorAction SilentlyContinue
        if ($null -ne $item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
            return $true
        }
        $current = [IO.Path]::GetDirectoryName($current)
    }
    return $false
}

function Get-ExclusionReason {
    param([string] $RelativePath)
    $leaf = ($RelativePath -split '/')[-1]
    if ($RelativePath -match '(^|/)(\.git|bin|obj|node_modules|\.venv|venv|__pycache__|\.pytest_cache|\.mypy_cache|\.ruff_cache|\.cache|\.idea|\.vs|\.playwright)(/|$)') {
        return 'Git internals / build / dependency / cache'
    }
    if ($leaf -match '^\.env($|\.)|^\.envrc$|^\.netrc$|^\.npmrc$|^\.pypirc$|^id_(rsa|ed25519|ecdsa|dsa)(\.|$)|^(credentials|secrets|tokens|private[-_]?key)([._-]|$)|\.(pem|key|pfx|p12|kdbx)$') {
        return 'Potential credential / secret file'
    }
    if ($RelativePath -match '(^|/)(secrets|credentials|private[-_]research|research[-_]lists)(/|$)' -or
        $leaf -match '^research[-_](list|selection)s?[-_].*\.(json|csv|xlsx)$') {
        return 'Potential private data'
    }
    if ($leaf -match '\.(pyc|pyo|tmp|bak|swp|log)$|^Thumbs\.db$|^desktop\.ini$|^\.DS_Store$') {
        return 'Temporary / local log / system file'
    }
    if ($RelativePath -notmatch '^tests/' -and $leaf -match '\.(sqlite3?|db)(-(wal|shm|journal))?$|\.(zip|7z|rar|tar|gz|bz2|xz|zst)$') {
        return 'Database / packaged archive outside tests'
    }
    return $null
}

function Add-ZipText {
    param([IO.Compression.ZipArchive] $Archive, [string] $Name, [string] $Content)
    $entry = $Archive.CreateEntry($Name, [IO.Compression.CompressionLevel]::Optimal)
    $writer = [IO.StreamWriter]::new($entry.Open(), $utf8)
    try { $writer.Write($Content) }
    finally { $writer.Dispose() }
    [void]$metadataEntries.Add($Name)
}

function Add-ZipFile {
    param([IO.Compression.ZipArchive] $Archive, [string] $Name, [string] $Source)
    $inputStream = [IO.File]::OpenRead($Source)
    try {
        $entry = $Archive.CreateEntry($Name, [IO.Compression.CompressionLevel]::Optimal)
        $entryStream = $entry.Open()
        try { $inputStream.CopyTo($entryStream) }
        finally { $entryStream.Dispose() }
    }
    finally { $inputStream.Dispose() }
}

# Validate the repository before creating any output.
if (-not [IO.Directory]::Exists($repo) -or (Test-ReparsePath $repo)) {
    throw 'Repository fehlt oder liegt auf einem Symlink/Junction.'
}
$actualRoot = [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath((Invoke-LocalGit @('rev-parse', '--show-toplevel')).TrimEnd("`r", "`n")))
if (-not $repo.Equals($actualRoot, $comparison)) {
    throw 'RepositoryRoot muss die Git-Wurzel sein.'
}
$repoPrefix = $repo.TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
if ($outputDirectory.Equals($repo, $comparison) -or $outputDirectory.StartsWith($repoPrefix, $comparison) -or (Test-ReparsePath $outputDirectory)) {
    throw 'Ausgabeverzeichnis muss ausserhalb des Repositorys liegen und darf keine Symlinks/Junctions enthalten.'
}

# Capture the same HEAD/status used in the metadata and the final consistency check.
$head = (Invoke-LocalGit @('rev-parse', 'HEAD')).Trim()
$status = Invoke-LocalGit @('status', '--porcelain=v2', '--branch', '--untracked-files=all')
$headShort = $head.Substring(0, 12)
$dirty = if (@($status -split "`n" | Where-Object { $_ -match '^[12u?] ' }).Count -gt 0) { '-dirty' } else { '' }
[void][IO.Directory]::CreateDirectory($outputDirectory)
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
$zipPath = Join-Path $outputDirectory "$name-ProjectContext-$headShort$dirty-$stamp.zip"
$partialPath = "$zipPath.$([Guid]::NewGuid().ToString('N')).partial"
$archive = $null
$fileStream = $null
$completed = $false
$createdPartial = $false
$metadataEntries = [Collections.Generic.List[string]]::new()
$included = [Collections.Generic.List[object]]::new()
$excluded = [Collections.Generic.List[object]]::new()
$totalBytes = 0L

try {
    $fileStream = [IO.File]::Open($partialPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
    $createdPartial = $true
    $archive = [IO.Compression.ZipArchive]::new($fileStream, [IO.Compression.ZipArchiveMode]::Create, $true)

    Write-Host "`nExportiere $name ..." -ForegroundColor Cyan
    $shortStatus = Invoke-LocalGit @('status', '--short', '--branch', '--untracked-files=all')
    $log = Invoke-LocalGit @('log', '-50', '--date=iso-strict', '--format=%H %ad %s')
    $unstaged = Invoke-LocalGit @('diff', '--no-ext-diff', '--no-textconv', '--stat')
    $staged = Invoke-LocalGit @('diff', '--cached', '--no-ext-diff', '--no-textconv', '--stat')
    $gitVersion = (Invoke-LocalGit @('--version')).Trim()

    Write-Host $shortStatus.TrimEnd()
    $gitInfo = @"
Repository: $name
Exported at: $((Get-Date).ToString('o'))
HEAD: $head

=== git status --short --branch ===
$shortStatus
=== git status --porcelain=v2 --branch ===
$status
=== git diff --stat (unstaged) ===
$unstaged
=== git diff --cached --stat (staged) ===
$staged
=== git log (last 50 commits) ===
$log
Note: Upstream information uses locally stored refs; no fetch was performed.
Remote URLs, Git configuration, reflogs and actual patch contents are not explicitly exported.
No absolute repository path field is generated. Git text is not anonymized.
"@
    Add-ZipText $archive "_context/$name/git-info.txt" $gitInfo

    [string]$rawPaths = Invoke-LocalGit @('ls-files', '--cached', '--others', '--exclude-standard', '-z')
    $paths = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($path in $rawPaths.Split([char]0, [StringSplitOptions]::RemoveEmptyEntries)) { [void]$paths.Add($path) }
    [string[]]$sortedPaths = @($paths)
    [Array]::Sort($sortedPaths, [StringComparer]::Ordinal)
    foreach ($relative in $sortedPaths) {
        $reason = $null
        $length = $null
        if ($relative -match '(^/|(^|/)\.\.?(/|$)|\\|:)' -or [IO.Path]::IsPathRooted($relative)) {
            $reason = 'Unsafe relative path'
        } else {
            $reason = Get-ExclusionReason $relative
        }
        if (-not $reason) {
            $source = Join-Path $repo $relative
            if (Test-ReparsePath $source) {
                $reason = 'Symlink / junction'
            } elseif (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
                $reason = 'Missing working-tree file or Git submodule'
            } else {
                $item = Get-Item -LiteralPath $source -Force
                $length = $item.Length
                if ($length -gt $maxBytes) { $reason = "File exceeds $MaxFileMiB MiB" }
            }
        }
        if ($reason) {
            $excluded.Add([pscustomobject]@{ Path = $relative; Bytes = $length; Reason = $reason })
            continue
        }
        Add-ZipFile $archive "$name/$relative" $source
        $included.Add([pscustomobject]@{ Path = $relative; Bytes = $length })
        $totalBytes += $length
    }

    # Catch common races; this is not an atomic snapshot.
    $headAfter = (Invoke-LocalGit @('rev-parse', 'HEAD')).Trim()
    $statusAfter = Invoke-LocalGit @('status', '--porcelain=v2', '--branch', '--untracked-files=all')
    if ($headAfter -cne $head -or $statusAfter -cne $status) {
        throw 'Git-Stand hat sich waehrend des Exports geaendert. Bitte erneut ausfuehren.'
    }
    Add-ZipText $archive "_context/$name/included-files.json" (ConvertTo-Json -InputObject ($included.ToArray()) -Depth 4)
    Add-ZipText $archive "_context/$name/excluded-files.json" (ConvertTo-Json -InputObject ($excluded.ToArray()) -Depth 4)
    $summary = '{0}: {1} Dateien, {2:N2} MiB unkomprimiert, {3} ausgeschlossene Git-Kandidaten' -f $name, $included.Count, ($totalBytes / 1MB), $excluded.Count
    Write-Host $summary -ForegroundColor Green

    $readme = @"
DLPXRECHNUNG PROJECT CONTEXT EXPORT
Created: $((Get-Date).ToString('o'))
PowerShell: $($PSVersionTable.PSVersion)
Git: $gitVersion
HEAD: $head
Archive: $([IO.Path]::GetFileName($zipPath))
The filename uses the first 12 HEAD characters and -dirty for local Git changes.
Maximum individual file size: $MaxFileMiB MiB

$summary
Total source files: $($included.Count)
Total source bytes (before compression): $totalBytes

$name/ contains current working-tree files, including local modifications
and non-ignored untracked files. This is NOT a Git clone or backup. The .git
directory, ignored untracked files, Git index contents and full commit
history are not included. Staged and unstaged changes are reported separately;
the exported content is the working-tree version.

_context/$name/git-info.txt records local HEAD, status, diff statistics and
recent commits (hash, author date and subject). included-files.json and
excluded-files.json list selected and skipped Git candidates, respectively.
Ignored untracked files are not enumerated in either list. Missing tracked
files are recorded as excluded, not replaced with their committed versions.

Historical report files, SVG versions, snapshots, baseline and reference data
are retained subject to the same filtering rules as other project files.
No absolute repository path field is generated. The local console displays
the full output path, but it is not written to the archive metadata.
No content-level secret scan or anonymization is performed. File contents,
relative filenames, branch names and commit subjects can contain sensitive
information, including references to local paths. Review the ZIP before sharing.
Do not edit the repository while exporting: this is not an atomic snapshot.
The Git status check cannot detect all changes to already modified files.
"@
    Add-ZipText $archive '_context/README.txt' $readme
    $archive.Dispose()
    $archive = $null
    $fileStream.Dispose()
    $fileStream = $null

    # Verify the central directory using the actual number of metadata entries.
    $checkStream = [IO.File]::OpenRead($partialPath)
    try {
        $checkZip = [IO.Compression.ZipArchive]::new($checkStream, [IO.Compression.ZipArchiveMode]::Read, $true)
        try {
            if ($checkZip.Entries.Count -ne ($included.Count + $metadataEntries.Count)) {
                throw 'ZIP-Pruefung fehlgeschlagen: unerwartete Anzahl von Eintraegen.'
            }
            foreach ($entryName in $metadataEntries) {
                if ($null -eq $checkZip.GetEntry($entryName)) {
                    throw 'ZIP-Pruefung fehlgeschlagen: Metadateneintrag fehlt.'
                }
            }
        }
        finally { $checkZip.Dispose() }
    }
    finally { $checkStream.Dispose() }
    $zipHash = (Get-FileHash -LiteralPath $partialPath -Algorithm SHA256).Hash
    [IO.File]::Move($partialPath, $zipPath)
    $completed = $true
}
finally {
    try { if ($null -ne $archive) { $archive.Dispose() } }
    finally {
        try { if ($null -ne $fileStream) { $fileStream.Dispose() } }
        finally {
            if (-not $completed -and $createdPartial -and [IO.File]::Exists($partialPath)) {
                [IO.File]::Delete($partialPath)
            }
        }
    }
}

$zipItem = Get-Item -LiteralPath $zipPath
Write-Host "`nZIP erfolgreich erstellt:" -ForegroundColor Green
Write-Host $zipItem.FullName
Write-Host ('ZIP-Groesse: {0:N2} MiB; Projektdateien: {1}' -f ($zipItem.Length / 1MB), $included.Count)
Write-Host 'SHA-256:'
Write-Host $zipHash
Write-Host 'Bitte ZIP vor dem Hochladen auf vertrauliche Inhalte pruefen.'
