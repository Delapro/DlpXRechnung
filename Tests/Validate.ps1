#requires -Version 7.0
param([Parameter(Mandatory)][string]$ResultsRoot,
      [Parameter(Mandatory)][string]$ReportRoot,
      [switch]$LatestValidators,
      [ValidateSet('net48','net11.0')][string[]]$Frameworks = @('net48','net11.0'))
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/TestHelpers.ps1"
if (-not $IsWindows) { throw 'PS-E-Rechnung validation currently requires Windows.' }
$root = Split-Path $PSScriptRoot -Parent
$lock = Get-Content -Raw (Join-Path $root 'build/Validators.json') | ConvertFrom-Json
$ReportRoot = [IO.Path]::GetFullPath($ReportRoot)
$ResultsRoot = (Resolve-Path -LiteralPath $ResultsRoot).Path
New-Item -ItemType Directory -Force $ReportRoot | Out-Null
$temp = Join-Path ([IO.Path]::GetTempPath()) ('dlp-validation-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force $temp | Out-Null
try {
    $repo = Join-Path $temp 'PS-E-Rechnung'
    & git init $repo
    if ($LASTEXITCODE) { throw 'git init failed' }
    & git -C $repo fetch --depth 1 https://github.com/Delapro/PS-E-Rechnung.git $lock.psERechnungCommit
    if ($LASTEXITCODE) { throw 'PS-E-Rechnung fetch failed' }
    & git -C $repo checkout --detach FETCH_HEAD
    if ($LASTEXITCODE) { throw 'PS-E-Rechnung checkout failed' }
    $actual = (& git -C $repo rev-parse HEAD).Trim()
    if ($LASTEXITCODE -or $actual -ne $lock.psERechnungCommit) { throw 'Unexpected PS-E-Rechnung commit' }
    . (Join-Path $repo 'PS-E-Rechnung.PS1')
    $install = Join-Path $temp 'tools'
    if ($LatestValidators) {
        Install-MustangProject -InstallPath $install | Out-Null
        Install-KoSITValidator -InstallPath $install | Out-Null
    } else {
        Install-MustangProject -InstallPath $install -ReleaseTag $lock.mustangTag | Out-Null
        Install-KoSITValidator -InstallPath $install -ValidatorTag $lock.kositTag -ConfigurationTag $lock.kositConfigurationTag | Out-Null
    }
    $summary = [Collections.Generic.List[object]]::new()
    $failures = 0
    foreach ($framework in $Frameworks) {
        $dir = Join-Path $ResultsRoot $framework
        $cases = @(Get-Content -Raw (Join-Path $dir 'manifest.json') | ConvertFrom-Json)
        if ($cases.Count -eq 0) { throw "Empty manifest for $framework" }
        foreach ($case in $cases) {
            if ($case.file -notmatch '^[a-zA-Z0-9_]+\.xml$') { throw 'Unexpected filename in manifest' }
            $expectedRule = [string]$case.expectedRule
            if ($expectedRule -ne '' -and ($case.validator -ne 'kosit' -or $expectedRule -cnotin @('BR-CL-24','BR-DEX-01'))) { throw 'Unexpected negative validation rule in manifest' }
            $expectedValid = $expectedRule -eq ''
            $file = Join-Path $dir $case.file
            $report = Join-Path $ReportRoot "$framework/$($case.file)"
            New-Item -ItemType Directory -Force $report | Out-Null
            try {
                switch ($case.validator) {
                    'mustang' { $r = Invoke-MustangCheck -File $file -InstallPath $install -ReportPath (Join-Path $report 'mustang.xml') }
                    'kosit' { $r = Invoke-XRechnungCheck -File $file -InstallPath $install -ReportDirectory $report }
                    default { throw 'Unknown validator in manifest' }
                }
                # A validator exception, missing result or unrelated rejection must never pass a negative test.
                $ruleFound = $false
                if (-not $expectedValid -and $null -ne $r -and $r.IsValid -eq $false) {
                    $ruleFound = @($r.Messages | Where-Object { $_.Code -ceq $expectedRule -and $_.Level -in @('error','fatal','fatalError') }).Count -gt 0
                }
                $passed = $null -ne $r -and $(if ($expectedValid) { $r.IsValid -eq $true } else { $r.IsValid -eq $false -and $ruleFound })
                $scenario = $null
                $accepted = $null
                # The supplied pinned KoSIT reports contain the matched scenario and assessment.
                # Inspect those directly instead of depending on newer PS-E-Rechnung profile properties.
                if ($case.validator -eq 'kosit' -and ($case.profile -ceq 'EXTENSION' -or -not $expectedValid)) {
                    $raw = @(Get-ChildItem -LiteralPath $report -Recurse -File -Filter '*-report.xml')
                    if ($raw.Count -ne 1) { throw 'Expected exactly one KoSIT XML report' }
                    $reportDoc = Read-TestXml $raw[0].FullName
                    $ns = [Xml.XmlNamespaceManager]::new($reportDoc.NameTable)
                    $ns.AddNamespace('rep','http://www.xoev.de/de/validator/varl/1')
                    $ns.AddNamespace('s','http://www.xoev.de/de/validator/framework/1/scenarios')
                    $scenario = [string]$reportDoc.SelectSingleNode('/rep:report/rep:scenarioMatched/s:scenario/s:name',$ns).InnerText
                    $acceptNode = $reportDoc.SelectSingleNode('/rep:report/rep:assessment/rep:accept',$ns)
                    $rejectNode = $reportDoc.SelectSingleNode('/rep:report/rep:assessment/rep:reject',$ns)
                    $accepted = $null -ne $acceptNode -and $null -eq $rejectNode
                    $rejected = $null -ne $rejectNode -and $null -eq $acceptNode
                    $scenarioMatches = $scenario -match 'XRechnung' -and $scenario -match 'CII' -and $(if ($case.profile -ceq 'EXTENSION') { $scenario -match 'extension' } else { $scenario -notmatch 'extension' })
                    $passed = $passed -and $scenarioMatches -and $(if ($expectedValid) { $accepted } else { $rejected })
                }
                if (-not $passed) { $failures++ }
                $summary.Add([pscustomobject]@{ Framework=$framework; File=$case.file; Validator=$case.validator; IsValid=($r.IsValid -eq $true); ExpectedValid=$expectedValid; ExpectedRule=$expectedRule; RuleFound=$ruleFound; Passed=[bool]$passed; Accepted=$accepted; Scenario=$scenario; Profile=$case.profile; Version=$r.Version; ConfigurationVersion=$r.ConfigurationVersion; Messages=$r.Messages })
                Write-Host "$framework $($case.file): valid=$($r.IsValid); expectedValid=$expectedValid; expectedRule=$expectedRule; passed=$passed"
            } catch {
                $failures++
                $summary.Add([pscustomobject]@{ Framework=$framework; File=$case.file; Validator=$case.validator; IsValid=$null; ExpectedValid=$expectedValid; ExpectedRule=$expectedRule; RuleFound=$false; Passed=$false; Error=$_.Exception.Message })
                Write-Warning $_.Exception.Message
            }
        }
    }
    $runIdentity = & (Join-Path $root 'build/Get-RunIdentity.ps1')
    @{PSERechnungCommit=$actual; LatestValidators=[bool]$LatestValidators; Pins=$lock; RunIdentity=$runIdentity; ComputerhofPin=(Get-Content -Raw (Join-Path $root 'build/Computerhof.version')).Trim(); Results=$summary} | ConvertTo-Json -Depth 12 | Set-Content -Encoding utf8 (Join-Path $ReportRoot 'summary.json')
    if ($failures -ne 0) { throw "$failures validation failure(s)" }
} finally { Remove-Item -LiteralPath $temp -Recurse -Force }
