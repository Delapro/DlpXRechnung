#requires -Version 7.0
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Title,
    [ValidateSet('success','failure','cancelled','skipped')][string]$Status = 'success',
    [string]$Description,
    [string[]]$ArtifactNames = @(),
    [string[]]$ArtifactPaths = @(),
    [string[]]$ArtifactUrls = @(),
    [string]$ValidationSummary,
    [string]$SummaryPath = $env:GITHUB_STEP_SUMMARY
)
$ErrorActionPreference = 'Stop'
if (-not $SummaryPath) { throw 'Set -SummaryPath for a local preview.' }
if ($ArtifactNames.Count -ne $ArtifactPaths.Count -or ($ArtifactUrls.Count -gt 0 -and $ArtifactUrls.Count -ne $ArtifactNames.Count)) { throw 'Artifact name/path/URL counts must match.' }
$lines = [Collections.Generic.List[string]]::new()
$symbols = @{success='✅';failure='❌';cancelled='⛔';skipped='⏭️'}
$meaning = @{
    'net48-dist' = '📦 Einzelne NET48-EXE (ILRepack) mit eingebetteten Lizenzinformationen'
    'DlpXRechnung.exe' = '🧪 Temporärer Direktupload derselben NET48-EXE ohne ZIP-Container'
    'xml-net48' = '🪟 Unter Windows erzeugte Testrechnungen und Manifest'
    'xml-net11.0' = '🐧 Unter Linux erzeugte Testrechnungen und Manifest'
    'validation-reports' = '📋 Mustang-/KoSIT-Prüfberichte beider Plattformen'
    'compatibility-reports' = '🔄 Berichte des zusätzlichen Tests mit aktuellen Validatoren'
    'Release-Dateien' = '📦 EXE, ZIP-Pakete und SHA256-Prüfsummen für das Release'
}
# GitHub renders HTML tables in Markdown summaries. Keep the expandable
# tree outside the table so it can use the full available width.
function ConvertTo-SummaryHtml {
    param([AllowEmptyString()][string]$Value)
    [Net.WebUtility]::HtmlEncode($Value)
}
$repo = if ($env:GITHUB_REPOSITORY) { $env:GITHUB_REPOSITORY } else { 'Delapro/DlpXRechnung' }
$server = if ($env:GITHUB_SERVER_URL) { $env:GITHUB_SERVER_URL } else { 'https://github.com' }
$ref = if ($env:GITHUB_SHA) { $env:GITHUB_SHA } else { 'main' }
$infoUrl = ConvertTo-SummaryHtml "$server/$repo/blob/$ref/docs/Workflows.md#artefakte"
$infoLink = '<a href="{0}">📚 Workflow-Infos</a>' -f $infoUrl
$lines.Add('<table>')
$lines.Add('<tr>')
$lines.Add(('<td><h2>{0}</h2></td>' -f (ConvertTo-SummaryHtml $Title)))
$lines.Add(('<td><strong>Status:</strong> {0} {1}</td>' -f $symbols[$Status], $Status))
if ($Description) { $lines.Add(('<td>{0}</td>' -f (ConvertTo-SummaryHtml $Description))) }
$lines.Add("<td>$infoLink</td>")
$lines.Add('</tr>')
$lines.Add('</table>')
$lines.Add('')
$identityLines = @(& "$PSScriptRoot/Get-RunIdentity.ps1" -Markdown)
foreach ($line in $identityLines) { $lines.Add($line) }
if ($Status -eq 'failure') {
    $lines.Add('Bei einem Fehler den ersten fehlgeschlagenen Schritt öffnen.')
    $lines.Add('')
}

function Add-Tree {
    param([string]$Directory, [string]$Prefix = '')
    $items = @(Get-ChildItem -LiteralPath $Directory | Sort-Object @{Expression={-not $_.PSIsContainer}}, Name)
    for ($i=0; $i -lt $items.Count; $i++) {
        $item = $items[$i]
        $last = $i -eq ($items.Count-1)
        $branch = if ($last) { '└── ' } else { '├── ' }
        $suffix = if ($item.PSIsContainer) { '/' } else { " ($($item.Length) B)" }
        $lines.Add("$Prefix$branch$($item.Name)$suffix")
        if ($item.PSIsContainer -and -not ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            $next = if ($last) { '    ' } else { '│   ' }
            Add-Tree $item.FullName ($Prefix + $next)
        }
    }
}

for ($i=0; $i -lt $ArtifactNames.Count; $i++) {
    $name = $ArtifactNames[$i]
    $path = $ArtifactPaths[$i]
    $url = if ($ArtifactUrls.Count) { $ArtifactUrls[$i] } else { '' }
    $lines.Add('<table>')
    $lines.Add('<tr>')
    $lines.Add(('<td><h3>{0}</h3></td>' -f (ConvertTo-SummaryHtml $name)))
    $lines.Add(('<td>{0}</td>' -f (ConvertTo-SummaryHtml ([string]$meaning[$name]))))
    if ($url) {
        $lines.Add(('<td><a href="{0}">⬇️ Artefakt öffnen</a></td>' -f (ConvertTo-SummaryHtml $url)))
    } elseif ($env:GITHUB_ACTIONS -and $name -ne 'Release-Dateien') {
        $lines.Add('<td>Kein Upload-Link vorhanden (Upload fehlgeschlagen oder übersprungen).</td>')
    }
    $lines.Add('</tr>')
    $lines.Add('</table>')
    $lines.Add('')
    if (-not (Test-Path -LiteralPath $path)) { $lines.Add('Keine Dateien erzeugt.'); $lines.Add(''); continue }
    $count = @(Get-ChildItem -LiteralPath $path -File -Recurse).Count
    $lines.Add('<details>')
    $lines.Add("<summary>📂 Inhalt anzeigen ($count Dateien)</summary>")
    $lines.Add('')
    $lines.Add('```text')
    $lines.Add("$name/")
    Add-Tree $path
    $lines.Add('```')
    $lines.Add('')
    $lines.Add('</details>')
    $lines.Add('')
}
if ($ValidationSummary -and (Test-Path -LiteralPath $ValidationSummary)) {
    $report = Get-Content -LiteralPath $ValidationSummary -Raw | ConvertFrom-Json
    $results = @($report.Results)
    $passed = @($results | Where-Object { if ($_.PSObject.Properties['Passed']) { $_.Passed -eq $true } else { $_.IsValid -eq $true } }).Count
    $lines.Add("**Validierung:** $passed / $($results.Count) Testerwartungen erfüllt.")
    $lines.Add('')
    $lines.Add('<details>')
    $lines.Add('<summary>🧾 Ergebnisse je Testrechnung</summary>')
    $lines.Add('')
    $lines.Add('| Plattform | Datei | Validator | Ergebnis |')
    $lines.Add('|---|---|---|---|')
    foreach ($case in $results) {
        $ok = if ($case.PSObject.Properties['Passed']) { $case.Passed -eq $true } else { $case.IsValid -eq $true }
        $state = if (-not $ok) { '❌ fehlgeschlagen' } elseif ($case.ExpectedValid -eq $false) { '✅ wie erwartet ungültig (' + $case.ExpectedRule + ')' } else { '✅ gültig' }
        $lines.Add("| $($case.Framework) | $($case.File) | $($case.Validator) | $state |")
    }
    $lines.Add('')
    $lines.Add('</details>')
    $lines.Add('')
} elseif ($ValidationSummary) {
    $lines.Add('Kein Validierungsbericht vorhanden. Keine erfolgreiche Validierung ableiten.')
    $lines.Add('')
}
# GitHub limits a step summary to 1 MiB. Keep a complete block or a short fallback.
$text = ($lines -join "`n") + "`n"
$encoding = [Text.UTF8Encoding]::new($false)
if ($encoding.GetByteCount($text) -gt 900000) { $text = "## $Title`n`nStatus: $Status. Dateiliste zu groß; Artefakte im Lauf öffnen.`n`n" + ($identityLines -join "`n") + "`n" }
[IO.File]::AppendAllText($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($SummaryPath), $text, $encoding)
