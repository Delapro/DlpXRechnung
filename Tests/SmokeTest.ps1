#requires -Version 7.0
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('net48','net11.0')][string]$Framework,
    [Parameter(Mandatory)][string]$Binary,
    [Parameter(Mandatory)][string]$Results,
    [Parameter(Mandatory)][string]$Version,
    [string]$ExpectedNotices
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/TestHelpers.ps1"
[Text.Encoding]::RegisterProvider([Text.CodePagesEncodingProvider]::Instance)
$Binary = (Resolve-Path -LiteralPath $Binary).Path
if ($ExpectedNotices) { $ExpectedNotices = (Resolve-Path -LiteralPath $ExpectedNotices).Path }
$identity = "DlpXRechnung $Version [$Framework] (Computerhof v18.3.0)"
$Results = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Results)
[IO.Directory]::CreateDirectory($Results) | Out-Null
$manifestPath = Join-Path $Results 'manifest.json'
# Invalidate previous manifest, never recursively delete a caller's output directory.
if (Test-Path -LiteralPath $manifestPath) { Remove-Item -LiteralPath $manifestPath -Force }
$fixture = Join-Path $PSScriptRoot 'sample.transfer.xml'
$baseline = Read-TestXml $fixture
$manifest = [Collections.Generic.List[object]]::new()
$work = Join-Path ([IO.Path]::GetTempPath()) ('DlpXRechnung test ' + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($work) | Out-Null
$utf8 = [Text.UTF8Encoding]::new($false, $true)

function Invoke-Cli {
    param([int]$Expected, [string[]]$Arguments = @())
    Invoke-TestProcess -Executable $executable -Arguments ($prefix + $Arguments) -WorkingDirectory $work -Expected $Expected
}

function New-Variant {
    param([string]$Name, [System.Collections.IDictionary]$Changes = @{})
    $doc = $baseline.CloneNode($true)
    if ($doc.FirstChild -is [Xml.XmlDeclaration]) { $doc.FirstChild.Encoding = "utf-8" }
    foreach ($path in $Changes.Keys) {
        $split = $path.LastIndexOf('/')
        $parent = $doc.DocumentElement.SelectSingleNode($path.Substring(0,$split))
        Assert-Test ($null -ne $parent) "Fixture parent missing: $path"
        $field = $path.Substring($split + 1)
        $element = $parent.SelectSingleNode($field)
        if ($null -eq $element) {
            $element = $doc.CreateElement($field)
            [void]$parent.AppendChild($element)
        }
        $element.InnerText = [string]$Changes[$path]
    }
    $file = Join-Path $work "$Name.transfer.xml"
    $settings = [Xml.XmlWriterSettings]::new()
    $settings.Encoding = $utf8
    $writer = [Xml.XmlWriter]::Create($file, $settings)
    try { $doc.Save($writer) } finally { $writer.Dispose() }
    return $file
}

function Write-TestInvoice {
    param([string]$Name, [string]$Source, [string]$Validator = 'mustang',
        [string]$Profile = 'EN16931', [string[]]$Extra = @(), [decimal]$Gross = 107, [string]$Kind = '380')
    $dest = Join-Path $work "$Name.xml"
    $run = Invoke-Cli -Expected 0 -Arguments (@($Source,$dest) + $Extra)
    Assert-Test ($run.StdOut.StartsWith($identity, [StringComparison]::Ordinal)) "$Name : wrong or missing build identity in stdout"
    $raw = [IO.File]::ReadAllBytes($dest)
    $null = Read-StrictUtf8 $raw
    $doc = Read-TestXml $dest
    $root = $doc.DocumentElement
    Assert-Test ($root.LocalName -ceq 'CrossIndustryInvoice' -and $root.NamespaceURI -ceq 'urn:un:unece:uncefact:data:standard:CrossIndustryInvoice:100') "$Name : wrong CII root"
    $text = $root.InnerText
    foreach ($word in @('Musterstraße','Prüfung','Schwäbisch')) { Assert-Test ($text.Contains($word)) "$Name : missing $word" }
    foreach ($word in @('FIKTIVER PATIENT','FIKTIVER BEHANDLER','DE001234')) { Assert-Test (-not $text.Contains($word)) "$Name : unexpected private fixture field" }
    $guid = $root.SelectSingleNode('.//*[local-name()="GuidelineSpecifiedDocumentContextParameter"]/*[local-name()="ID"]').InnerText.ToLowerInvariant()
    switch ($Profile) {
        'XRECHNUNG' {
            Assert-Test ($guid.Contains('xrechnung_3.0')) "$Name : wrong XRechnung guideline"
            if ($Gross -gt 0) { Assert-Test ($text.Contains('#SKONTO#')) "$Name : missing XRechnung Skonto" }
        }
        'EXTENDED' { Assert-Test ($guid.Contains('extended')) "$Name : wrong EXTENDED guideline" }
        default { Assert-Test ($guid.Contains('en16931') -and -not $guid.Contains('extended') -and -not $guid.Contains('xrechnung')) "$Name : wrong EN16931 guideline" }
    }
    Assert-Test ($root.SelectSingleNode('./*[local-name()="ExchangedDocument"]/*[local-name()="TypeCode"]').InnerText -ceq $Kind) "$Name : wrong document type"
    $header = $root.SelectSingleNode('.//*[local-name()="SpecifiedTradeSettlementHeaderMonetarySummation"]')
    $actualGross = [decimal]::Parse($header.SelectSingleNode('./*[local-name()="GrandTotalAmount"]').InnerText, [Globalization.CultureInfo]::InvariantCulture)
    Assert-Test ($actualGross -eq $Gross) "$Name : incorrect gross amount $actualGross (expected $Gross)"
    Copy-Item -LiteralPath $dest -Destination (Join-Path $Results "$Name.xml") -Force
    $manifest.Add([ordered]@{file="$Name.xml";validator=$Validator;profile=$Profile})
    return $dest
}

try {
    $prefix = @()
    if ($Framework -eq 'net48') {
        $executable = Join-Path $work 'DlpXRechnung.exe'
        Copy-Item -LiteralPath $Binary -Destination $executable
    } else {
        $executable = 'dotnet'
        $prefix = @($Binary)
    }
    Copy-Item -LiteralPath $fixture -Destination (Join-Path $work 'sample.transfer.xml')
    $helpText = (Invoke-Cli -Expected 0).StdOut
    Assert-Test ($helpText.StartsWith($identity, [StringComparison]::Ordinal)) 'Help: wrong build identity'
    Assert-Test ($helpText.Contains('--help') -and $helpText.Contains('--log-file') -and $helpText.Contains('--export-licenses')) 'Help incomplete'
    foreach ($arg in @('--help','-h')) { Assert-Test ((Invoke-Cli 0 @($arg)).StdOut -ceq $helpText) "Help differs: $arg" }
    Assert-Test ((Invoke-Cli 0 @('--version')).StdOut.Trim() -ceq $identity) 'Wrong version or target framework'
    $beforeDisplay = @(Get-ChildItem -LiteralPath $work -Force).Count
    $licenses = (Invoke-Cli 0 @('--licenses')).StdOut
    Assert-Test (@(Get-ChildItem -LiteralPath $work -Force).Count -eq $beforeDisplay) 'License display unexpectedly created files'
    Assert-Test ($licenses.StartsWith($identity, [StringComparison]::Ordinal)) 'License output: wrong build identity'
    Assert-Test ($licenses.Contains('Apache License')) 'License missing'
    $licenseNames = @('LICENSE','NOTICE','THIRD-PARTY-NOTICES.txt')
    $repo = Split-Path $PSScriptRoot -Parent
    $expectedFiles = @{
        'LICENSE' = Join-Path $repo 'LICENSE'
        'NOTICE' = Join-Path $repo 'NOTICE'
        'THIRD-PARTY-NOTICES.txt' = $ExpectedNotices
    }
    # Both modes work from the isolated EXE (NET48) or normal build (NET11).
    $exportDir = Join-Path $work 'exported licenses'
    $export = Invoke-Cli 0 @('--export-licenses', $exportDir)
    Assert-Test ($export.StdOut.StartsWith($identity, [StringComparison]::Ordinal)) 'License export: wrong build identity'
    Invoke-Cli 0 @('--export-licenses') | Out-Null
    Assert-Test (@(Get-ChildItem -LiteralPath $exportDir -Force).Count -eq 3) 'Expected exactly three exported license files'
    foreach ($name in $licenseNames) {
        $exported = Join-Path $exportDir $name
        $bytes = [IO.File]::ReadAllBytes($exported)
        Assert-Test ($bytes.Length -gt 0) "Empty license: $name"
        $text = Read-StrictUtf8 $bytes
        Assert-Test ($licenses.Contains($text)) "License display and export differ: $name"
        $hash = (Get-FileHash -LiteralPath $exported -Algorithm SHA256).Hash
        Assert-Test ($hash -ceq (Get-FileHash -LiteralPath (Join-Path $work $name) -Algorithm SHA256).Hash) "Default and explicit export differ: $name"
        if ($expectedFiles[$name]) {
            Assert-Test ($hash -ceq (Get-FileHash -LiteralPath $expectedFiles[$name] -Algorithm SHA256).Hash) "Export differs from build license: $name"
        }
    }
    # Build.ps1 passes GeneratedNotices.txt; standalone artifact tests may not have it.
    if (-not $ExpectedNotices) { Write-Host 'No -ExpectedNotices supplied: generated notice byte comparison not available for this standalone test.' }
    $thirdPartyText = Read-StrictUtf8 ([IO.File]::ReadAllBytes((Join-Path $exportDir 'THIRD-PARTY-NOTICES.txt')))
    Assert-Test ($thirdPartyText.Contains('Upstream commit:') -and $thirdPartyText.Contains('Apache License')) 'Generated third-party notices incomplete'
    $collision = Join-Path $work 'license collision'
    [IO.Directory]::CreateDirectory($collision) | Out-Null
    $sentinel = Join-Path $collision 'NOTICE'
    [IO.File]::WriteAllText($sentinel, 'do not overwrite', $utf8)
    Invoke-Cli 4 @('--export-licenses', $collision) | Out-Null
    Assert-Test ([IO.File]::ReadAllText($sentinel) -ceq 'do not overwrite') 'Existing license file overwritten'
    Assert-Test (@(Get-ChildItem -LiteralPath $collision -Force).Count -eq 1) 'Partial export despite existing target'
    Invoke-Cli 4 @('--export-licenses', $exportDir) | Out-Null
    Invoke-Cli 4 @('--export-licenses', $sentinel) | Out-Null
    Invoke-Cli 2 @('--export-licenses','--debug') | Out-Null
    Invoke-Cli 2 @('--export-licenses','dir1','dir2') | Out-Null
    $badOption = Invoke-Cli 2 @('--no-such-option')
    Assert-Test ($badOption.StdErr.Contains($identity)) 'Error output: wrong or missing build identity'
    Invoke-Cli 2 @('--debug') | Out-Null
    Invoke-Cli 2 @('--quiet','--verbose','sample.transfer.xml','bad.xml') | Out-Null
    Invoke-Cli 2 @('sample.transfer.xml','bad.xml','--log-file') | Out-Null
    Invoke-Cli 2 @('sample.transfer.xml','bad.pdf') | Out-Null
    Invoke-Cli 2 @('sample.transfer.xml','sample.transfer.xml') | Out-Null
    Invoke-Cli 2 @('sample.transfer.xml','bad.xml','--log-file','sample.transfer.xml') | Out-Null
    Invoke-Cli 2 @('sample.transfer.xml','bad.xml','--log-file','PrnDrv.LOG') | Out-Null
    Invoke-Cli 4 @('missing.xml','bad.xml') | Out-Null
    [IO.File]::WriteAllText((Join-Path $work 'malformed.xml'), '<broken>', $utf8)
    Invoke-Cli 3 @('malformed.xml','bad.xml') | Out-Null
    [IO.File]::WriteAllText((Join-Path $work 'xxe.xml'), '<!DOCTYPE x [<!ENTITY xxe SYSTEM "file:///etc/passwd">]><x>&xxe;</x>', $utf8)
    Invoke-Cli 3 @('xxe.xml','bad.xml') | Out-Null
    $sample = Write-TestInvoice -Name sample -Source (Join-Path $work 'sample.transfer.xml') -Extra @('--debug')
    $log = [IO.File]::ReadAllBytes((Join-Path $work 'DlpXRechnung.log'))
    Assert-Test (-not (Test-Utf8Bom $log)) 'UTF-8 log contains a BOM'
    $logText = Read-StrictUtf8 $log
    Assert-Test ($logText.Contains($identity)) 'Debug log: wrong or missing build identity'
    Assert-Test ($logText.Contains('Plausibilitätsprüfung')) 'Expected UTF-8 success message missing from log'
    Assert-Test (-not $logText.Contains('FIKTIVER')) 'Private fixture field in log'
    Assert-Test (-not (Test-Path -LiteralPath (Join-Path $work 'PrnDrv.LOG'))) 'PrnDrv.LOG created'
    Invoke-Cli 0 @('sample.transfer.xml','sample.xml','--quiet') | Out-Null
    Assert-Test ((Invoke-Cli 0 @('sample.transfer.xml','quiet.xml','--quiet')).StdOut -ceq '') 'Quiet mode wrote stdout'
    Invoke-Cli 0 @('--verbose','--log-file','custom log.txt','--','sample.transfer.xml','verbose.xml') | Out-Null
    $customLog = Read-StrictUtf8 ([IO.File]::ReadAllBytes((Join-Path $work 'custom log.txt')))
    Assert-Test ($customLog.Contains($identity)) 'Custom log: wrong or missing build identity'
    $quietLogRun = Invoke-Cli 0 @('sample.transfer.xml','quiet.xml','--quiet','--log-file','quiet.log')
    Assert-Test ($quietLogRun.StdOut -ceq '') 'Quiet mode with log wrote stdout'
    $quietLog = Read-StrictUtf8 ([IO.File]::ReadAllBytes((Join-Path $work 'quiet.log')))
    Assert-Test ($quietLog.Contains($identity)) 'Quiet mode log: wrong or missing build identity'
    Write-TestInvoice utf8 (New-Variant utf8) | Out-Null
    Write-TestInvoice extended (New-Variant extended @{'ExportSettings/Profile'='EXTENDED'}) -Profile EXTENDED | Out-Null
    Write-TestInvoice legacy20 (New-Variant legacy20 @{'ExportSettings/Version'='2.0'}) | Out-Null
    Write-TestInvoice xr (New-Variant xr @{'ExportSettings/Format'='XRECHNUNG';'ExportSettings/Profile'='AUTO'}) -Validator kosit -Profile XRECHNUNG | Out-Null
    Write-TestInvoice hybrid_xr (New-Variant hybrid_xr @{'ExportSettings/Profile'='XRECHNUNG'}) -Validator kosit -Profile XRECHNUNG | Out-Null
    Write-TestInvoice zero (New-Variant zero @{'Taxes/VatRate'='0';'Taxes/TaxAmount'='0';'Totals/TaxAmount'='0';'Totals/GrossAmount'='100';'Lines/Line/VatRate'='0';'Taxes/TaxCategory'='Z'}) -Gross 100 | Out-Null
    Write-TestInvoice correction (New-Variant correction @{'Head/DocumentType'='384';'Head/OriginalInvoiceNo'='TEST-2026-000';'Head/OriginalInvoiceDate'='2026-12-01'}) -Kind 384 | Out-Null
    Write-TestInvoice credit (New-Variant credit @{'Head/DocumentType'='381';'Head/OriginalInvoiceNo'='TEST-2026-000';'Head/OriginalInvoiceDate'='2026-12-01'}) -Kind 381 | Out-Null
    Write-TestInvoice rounding (New-Variant rounding @{'Lines/Line/Quantity'='3';'Lines/Line/UnitPrice'='33.3333'}) | Out-Null
    Write-TestInvoice split_discount (New-Variant split_discount @{'Payment/SkontoMat'='1';'Payment/SkontoBasisLeis'='80';'Payment/SkontoBasisMat'='27'}) | Out-Null
    $negative = [ordered]@{
        peppol = @{'ExportSettings/ValidationRules'='PEPPOL'}
        unsupported = @{'ExportSettings/Version'='2.6'}
        badtotal = @{'Totals/GrossAmount'='108'}
        discount = @{'Payment/SkontoMat'='1'}
        'no-reference' = @{'Head/DocumentType'='384'}
        'no-tax-category' = @{'Taxes/VatRate'='0';'Taxes/TaxAmount'='0';'Totals/TaxAmount'='0';'Totals/GrossAmount'='100';'Lines/Line/VatRate'='0'}
    }
    foreach ($name in $negative.Keys) {
        $before = [Convert]::ToBase64String([IO.File]::ReadAllBytes($sample))
        Invoke-Cli 3 @((New-Variant $name $negative[$name]),$sample) | Out-Null
        Assert-Test ([Convert]::ToBase64String([IO.File]::ReadAllBytes($sample)) -ceq $before) "$name : existing target changed on failure"
    }
    Assert-Test (-not (Test-Path -LiteralPath (Join-Path $work 'bad.xml'))) 'Unexpected bad.xml'
    foreach ($pattern in @('*.pdf','*.ZUGFERD.OK','.dlpx-*')) {
        Assert-Test (@(Get-ChildItem -LiteralPath $work -Force -Filter $pattern).Count -eq 0) "Unexpected file: $pattern"
    }
    if ($Framework -eq 'net48') {
        foreach ($pattern in @('*.dll','*.exe.config')) { Assert-Test (@(Get-ChildItem -LiteralPath $work -Force -Filter $pattern).Count -eq 0) "Single EXE test: unexpected $pattern" }
    }
    Assert-Test ($manifest.Count -eq 11) 'Incomplete test manifest'
    [IO.File]::WriteAllText($manifestPath, (ConvertTo-Json -InputObject ($manifest.ToArray()) -Depth 4), $utf8)
    Write-Host "$Framework : $($manifest.Count) invoices and negative/CLI tests passed"
} finally { Remove-Item -LiteralPath $work -Recurse -Force }
