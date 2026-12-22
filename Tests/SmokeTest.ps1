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
    param([string]$Name, [System.Collections.IDictionary]$Changes = @{}, [object[]]$Allowances = @())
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
    foreach ($fields in $Allowances) {
        $line = $doc.DocumentElement.SelectSingleNode('Lines/Line').CloneNode($true)
        foreach ($field in $fields.Keys) {
            $element = $line.SelectSingleNode($field)
            if ($null -eq $element) {
                $element = $doc.CreateElement($field)
                [void]$line.AppendChild($element)
            }
            $element.InnerText = [string]$fields[$field]
        }
        [void]$doc.DocumentElement.SelectSingleNode('Lines').AppendChild($line)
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
        [string]$Profile = 'EN16931', [string[]]$Extra = @(), [decimal]$Gross = 107, [string]$Kind = '380', [switch]$NoSkonto)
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
            if ($Gross -gt 0 -and -not $NoSkonto) { Assert-Test ($text.Contains('#SKONTO#')) "$Name : missing XRechnung Skonto" }
            if ($NoSkonto) { Assert-Test (-not $text.Contains('#SKONTO#')) "$Name : unexpected XRechnung Skonto" }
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

function Assert-AvxExtensions {
    param([string]$Path, [string]$Terms, [decimal[]]$Allowances = @(), [decimal]$Net = 100,
        [string]$Category = 'S', [decimal]$Rate = 7, [string]$Exemption = '', [string[]]$Reasons = @())
    $doc = Read-TestXml $Path
    $header = $doc.DocumentElement.SelectSingleNode('.//*[local-name()="ApplicableHeaderTradeSettlement"]')
    $sums = $header.SelectSingleNode('./*[local-name()="SpecifiedTradeSettlementHeaderMonetarySummation"]')
    $culture = [Globalization.CultureInfo]::InvariantCulture
    Assert-Test (@($doc.DocumentElement.SelectNodes('.//*[local-name()="IncludedSupplyChainTradeLineItem"]')).Count -eq 1) 'Discount leaked into invoice lines'
    Assert-Test ([decimal]::Parse($sums.SelectSingleNode('./*[local-name()="LineTotalAmount"]').InnerText, $culture) -eq 100) 'BT-106 mismatch'
    Assert-Test ([decimal]::Parse($sums.SelectSingleNode('./*[local-name()="TaxBasisTotalAmount"]').InnerText, $culture) -eq $Net) 'BT-109 mismatch'
    $nodes = @($header.SelectNodes('./*[local-name()="SpecifiedTradeAllowanceCharge"]'))
    Assert-Test ($nodes.Count -eq $Allowances.Count) 'BG-20 count mismatch'
    if ($Allowances.Count -gt 0) {
        $expectedTotal = [decimal]0
        for ($i = 0; $i -lt $Allowances.Count; $i++) {
            $node = $nodes[$i]
            Assert-Test ($node.SelectSingleNode('./*[local-name()="ChargeIndicator"]/*[local-name()="Indicator"]').InnerText -ceq 'false') 'Discount not an allowance'
            Assert-Test ([decimal]::Parse($node.SelectSingleNode('./*[local-name()="ActualAmount"]').InnerText, $culture) -eq $Allowances[$i]) 'BT-92 mismatch'
            Assert-Test ($node.SelectSingleNode('./*[local-name()="Reason"]').InnerText -ceq $Reasons[$i]) 'BT-97 mismatch'
            Assert-Test ($node.SelectSingleNode('./*[local-name()="CategoryTradeTax"]/*[local-name()="CategoryCode"]').InnerText -ceq $Category) 'BT-95 mismatch'
            Assert-Test ([decimal]::Parse($node.SelectSingleNode('./*[local-name()="CategoryTradeTax"]/*[local-name()="RateApplicablePercent"]').InnerText, $culture) -eq $Rate) 'BT-96 mismatch'
            $expectedTotal += $Allowances[$i]
        }
        Assert-Test ([decimal]::Parse($sums.SelectSingleNode('./*[local-name()="AllowanceTotalAmount"]').InnerText, $culture) -eq $expectedTotal) 'BT-107 mismatch'
    }
    $tax = $header.SelectSingleNode('./*[local-name()="ApplicableTradeTax"]')
    Assert-Test ($tax.SelectSingleNode('./*[local-name()="CategoryCode"]').InnerText -ceq $Category) 'BT-118 mismatch'
    if ($Exemption -ne '') {
        Assert-Test ($tax.SelectSingleNode('./*[local-name()="ExemptionReason"]').InnerText -ceq $Exemption) 'BT-120 mismatch'
    }
    $text = @($header.SelectNodes('./*[local-name()="SpecifiedTradePaymentTerms"]/*[local-name()="Description"]'))
    Assert-Test ($text.Count -eq 1 -and $text[0].InnerText.TrimEnd() -ceq $Terms) 'BT-20 mismatch'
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
    Assert-Test ($helpText.Contains('--help') -and $helpText.Contains('--log-file') -and $helpText.Contains('--export-licenses') -and $helpText.Contains('--mock') -and $helpText.Contains('--mock-exitcode') -and $helpText.Contains('DLPXRECHNUNG_ALLOW_MOCK')) 'Help incomplete'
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
    # Mock tests use isolated work files, never the invoice manifest or validator inputs.
    $previousMock = [Environment]::GetEnvironmentVariable('DLPXRECHNUNG_ALLOW_MOCK', 'Process')
    try {
        $mockInput = Join-Path $work 'sample.transfer.xml'
        $mockOutput = Join-Path $work 'mock.xml'
        $mockLog = Join-Path $work 'mock.log'
        [Environment]::SetEnvironmentVariable('DLPXRECHNUNG_ALLOW_MOCK', $null, 'Process')
        $denied = Invoke-Cli 2 @($mockInput,$mockOutput,'--mock','--log-file',$mockLog)
        Assert-Test ($denied.StdErr.Contains('MOCK') -and $denied.StdErr.Contains('DLPXRECHNUNG_ALLOW_MOCK')) 'Mock gate not reported'
        Assert-Test (-not (Test-Path -LiteralPath $mockOutput)) 'Denied mock wrote output'
        [Environment]::SetEnvironmentVariable('DLPXRECHNUNG_ALLOW_MOCK', 'true', 'Process')
        Invoke-Cli 2 @($mockInput,$mockOutput,'--mock') | Out-Null
        Assert-Test (-not (Test-Path -LiteralPath $mockOutput)) 'Invalid mock gate wrote output'
        [Environment]::SetEnvironmentVariable('DLPXRECHNUNG_ALLOW_MOCK', '1', 'Process')
        foreach ($invalid in @(
            ,@('--mock-exitcode','5')
            ,@('--mock','--mock-exitcode')
            ,@('--mock','--mock-exitcode','1')
            ,@('--mock','--mock-exitcode','6')
            ,@('--mock','--mock-exitcode','-1')
            ,@('--mock','--mock-exitcode','abc')
            ,@('--mock','--mock-exitcode','5','--mock-exitcode','0')
        )) {
            Invoke-Cli 2 (@($mockInput,$mockOutput) + $invalid) | Out-Null
            Assert-Test (-not (Test-Path -LiteralPath $mockOutput)) 'Invalid mock options wrote output'
        }
        foreach ($code in @(2,3,4,5)) {
            $failed = Invoke-Cli $code @($mockInput,$mockOutput,'--mock','--mock-exitcode',"$code",'--log-file',$mockLog)
            Assert-Test ($failed.StdErr.Contains("FEHLER $code") -and $failed.StdErr.Contains('simulierter Fehler')) 'Simulated error not identified'
            Assert-Test (-not (Test-Path -LiteralPath $mockOutput)) 'Simulated error created output'
        }
        $wrongRoot = Join-Path $work 'mock-wrong-root.xml'
        [IO.File]::WriteAllText($wrongRoot, '<wrong version="1.0"/>', $utf8)
        $missingSection = Join-Path $work 'mock-missing-section.xml'
        [IO.File]::WriteAllText($missingSection, '<DelaproInvoiceTransfer version="1.0"><ExportSettings/></DelaproInvoiceTransfer>', $utf8)
        foreach ($badInput in @('malformed.xml','xxe.xml',$wrongRoot,$missingSection,(New-Variant mock_bad_settings @{'ExportSettings/Format'='INVALID'}),(New-Variant mock_bad_date @{'Head/InvoiceDate'='invalid'}))) {
            Invoke-Cli 3 @($badInput,$mockOutput,'--mock','--mock-exitcode','5') | Out-Null
            Assert-Test (-not (Test-Path -LiteralPath $mockOutput)) 'Invalid input wrote mock output'
        }
        Invoke-Cli 4 @('missing.xml',$mockOutput,'--mock','--mock-exitcode','5') | Out-Null
        Assert-Test (-not (Test-Path -LiteralPath $mockOutput)) 'Missing input wrote mock output'
        $success = Invoke-Cli 0 @($mockInput,$mockOutput,'--mock','--log-file',$mockLog)
        Assert-Test ($success.StdOut.Contains('MOCK: OK') -and $success.StdErr.Contains('MOCK:')) 'Mock success not identified'
        $mockBytes = [IO.File]::ReadAllBytes($mockOutput)
        $mockText = Read-StrictUtf8 $mockBytes
        $mockDoc = Read-TestXml $mockOutput
        Assert-Test ($mockDoc.DocumentElement.Name -ceq 'DlpXRechnungMock' -and $mockDoc.DocumentElement.GetAttribute('mock') -ceq 'true' -and $mockDoc.DocumentElement.GetAttribute('version') -ceq '1.0') 'Wrong mock XML marker'
        Assert-Test ($mockDoc.DocumentElement.ChildNodes.Count -eq 0 -and -not $mockText.Contains('CrossIndustryInvoice')) 'Mock contains unexpected invoice data'
        # A sentinel detects overwrite even when output generation would be deterministic.
        [IO.File]::WriteAllText($mockOutput, 'existing target', $utf8)
        foreach ($code in @(2,3,4,5)) {
            Invoke-Cli $code @($mockInput,$mockOutput,'--mock','--mock-exitcode',"$code") | Out-Null
            Assert-Test ([IO.File]::ReadAllText($mockOutput) -ceq 'existing target') 'Simulated error changed existing output'
        }
        Invoke-Cli 3 @('malformed.xml',$mockOutput,'--mock') | Out-Null
        Assert-Test ([IO.File]::ReadAllText($mockOutput) -ceq 'existing target') 'Invalid mock input changed existing output'
        # Explicit 0, UTF-8 input, quiet and replacement; deliberately invalid business totals
        # must not invoke the productive mapper (basic mock checks only).
        $basic = New-Variant mock_basic @{'Totals/GrossAmount'='108';'Seller/Name'='Name'}
        $quietMock = Invoke-Cli 0 @($basic,$mockOutput,'--mock','--mock-exitcode','0','--quiet','--log-file',$mockLog)
        Assert-Test ($quietMock.StdOut -ceq '' -and $quietMock.StdErr.Contains('MOCK:')) 'Mock quiet mode did not warn on stderr'
        Assert-Test ([Convert]::ToBase64String([IO.File]::ReadAllBytes($mockOutput)) -ceq [Convert]::ToBase64String($mockBytes)) 'Mock output contains unexpected data or failed to replace target'
        $mockLogText = Read-StrictUtf8 ([IO.File]::ReadAllBytes($mockLog))
        Assert-Test ($mockLogText.Contains($identity) -and $mockLogText.Contains('MOCK:') -and $mockLogText.Contains('MOCK: simulierter Exitcode 5') -and $mockLogText.Contains('FEHLER 5') -and $mockLogText.Contains('MOCK: OK')) 'Mock log incomplete'
        Invoke-Cli 4 @($mockInput,(Join-Path $work 'missing-directory/mock.xml'),'--mock') | Out-Null
        # Even with the gate set, the ordinary call must produce real CII and reject invalid totals.
        $normal = Join-Path $work 'mock-gate-normal.xml'
        $normalRun = Invoke-Cli 0 @($mockInput,$normal)
        Assert-Test ((Read-TestXml $normal).DocumentElement.LocalName -ceq 'CrossIndustryInvoice' -and -not $normalRun.StdErr.Contains('MOCK:')) 'Gate alone enabled mock'
        Invoke-Cli 3 @($basic,$normal) | Out-Null
        [Environment]::SetEnvironmentVariable('DLPXRECHNUNG_ALLOW_MOCK', $null, 'Process')
        $before = [Convert]::ToBase64String([IO.File]::ReadAllBytes($mockOutput))
        Invoke-Cli 2 @($mockInput,$mockOutput,'--mock') | Out-Null
        Assert-Test ([Convert]::ToBase64String([IO.File]::ReadAllBytes($mockOutput)) -ceq $before) 'Denied mock changed existing output'
    } finally { [Environment]::SetEnvironmentVariable('DLPXRECHNUNG_ALLOW_MOCK', $previousMock, 'Process') }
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
    # Current AVX fields (synthetic data, original CP1252 fixture stays byte-exact).
    $termsText = "Zahlungsvereinbarung: Prüfung & <Test>.`nBitte Rechnungsnummer angeben."
    $termsXr = "$termsText`n#SKONTO#TAGE=10#PROZENT=2.00#"
    $termsZf = "$termsText`n2,00% Skonto innerhalb 10 Tagen auf Rechnungsbetrag"
    $discount1 = @{LineNo='2';PosNo='2';ItemNo='899900FREI';Description='Rabatt 10%';Quantity='-1';UnitPrice='10';LineAmount='-10';IsDocumentAllowance='true'}
    $discount2 = @{LineNo='3';PosNo='3';ItemNo='899900FREI';Description='Rabatt 5%';Quantity='-1';UnitPrice='5';LineAmount='-5';IsDocumentAllowance='true'}
    $avxChanges = @{'Payment/PaymentTerms'=$termsText;'Lines/Line/IsDocumentAllowance'='false';'Taxes/TaxCategory'='S';'Taxes/TaxExemptionReason'=''}
    $xrChanges = $avxChanges.Clone(); $xrChanges['ExportSettings/Format']='XRECHNUNG'; $xrChanges['ExportSettings/Profile']='AUTO'
    $one = $avxChanges.Clone(); $one['Totals/NetAmount']='90'; $one['Taxes/TaxBase']='90'; $one['Totals/TaxAmount']='6.30'; $one['Taxes/TaxAmount']='6.30'; $one['Totals/GrossAmount']='96.30'
    $two = $xrChanges.Clone(); $two['Totals/NetAmount']='85'; $two['Taxes/TaxBase']='85'; $two['Totals/TaxAmount']='5.95'; $two['Taxes/TaxAmount']='5.95'; $two['Totals/GrossAmount']='90.95'
    $path = Write-TestInvoice avx_terms_xr (New-Variant avx_terms_xr $xrChanges) -Validator kosit -Profile XRECHNUNG
    Assert-AvxExtensions $path $termsXr
    $noSkonto = $xrChanges.Clone(); $noSkonto['Payment/SkontoLeis']='0'; $noSkonto['Payment/SkontoMat']='0'
    $path = Write-TestInvoice avx_terms_no_skonto (New-Variant avx_terms_no_skonto $noSkonto) -Validator kosit -Profile XRECHNUNG -NoSkonto
    Assert-AvxExtensions $path $termsText
    $emptyTerms = $xrChanges.Clone(); $emptyTerms['Payment/PaymentTerms']=''
    $path = Write-TestInvoice avx_empty_terms (New-Variant avx_empty_terms $emptyTerms) -Validator kosit -Profile XRECHNUNG
    Assert-AvxExtensions $path '#SKONTO#TAGE=10#PROZENT=2.00#'
    $path = Write-TestInvoice avx_allowance (New-Variant avx_allowance $one @($discount1)) -Gross 96.30
    Assert-AvxExtensions $path $termsZf -Allowances @(10) -Net 90 -Reasons @('Rabatt 10%')
    $path = Write-TestInvoice avx_allowance_xr (New-Variant avx_allowance_xr $two @($discount1,$discount2)) -Validator kosit -Profile XRECHNUNG -Gross 90.95
    Assert-AvxExtensions $path $termsXr -Allowances @(10,5) -Net 85 -Reasons @('Rabatt 10%','Rabatt 5%')
    $legacy = $one.Clone(); $legacy['ExportSettings/Version']='2.0'
    $path = Write-TestInvoice avx_allowance_20 (New-Variant avx_allowance_20 $legacy @($discount1)) -Gross 96.30
    Assert-AvxExtensions $path $termsZf -Allowances @(10) -Net 90 -Reasons @('Rabatt 10%')
    $extendedAvx = $one.Clone(); $extendedAvx['ExportSettings/Profile']='EXTENDED'
    $path = Write-TestInvoice avx_allowance_extended (New-Variant avx_allowance_extended $extendedAvx @($discount1)) -Profile EXTENDED -Gross 96.30
    Assert-AvxExtensions $path $termsZf -Allowances @(10) -Net 90 -Reasons @('Rabatt 10%')
    $exempt = $two.Clone(); $exempt['Taxes/TaxCategory']='E'; $exempt['Taxes/TaxExemptionReason']='Steuerbefreiung nach § 4 Nr. 14 UStG'; $exempt['Taxes/VatRate']='0'; $exempt['Lines/Line/VatRate']='0'; $exempt['Taxes/TaxAmount']='0'; $exempt['Totals/TaxAmount']='0'; $exempt['Totals/GrossAmount']='85'
    $exemptDiscount1 = $discount1.Clone(); $exemptDiscount1['VatRate']='0'
    $exemptDiscount2 = $discount2.Clone(); $exemptDiscount2['VatRate']='0'
    $path = Write-TestInvoice avx_exempt_xr (New-Variant avx_exempt_xr $exempt @($exemptDiscount1,$exemptDiscount2)) -Validator kosit -Profile XRECHNUNG -Gross 85
    Assert-AvxExtensions $path $termsXr -Allowances @(10,5) -Net 85 -Category E -Rate 0 -Exemption $exempt['Taxes/TaxExemptionReason'] -Reasons @('Rabatt 10%','Rabatt 5%')
    $zeroTax = $exempt.Clone(); $zeroTax['Taxes/TaxCategory']='Z'; $zeroTax['Taxes/TaxExemptionReason']=''
    $path = Write-TestInvoice avx_zero_tax_xr (New-Variant avx_zero_tax_xr $zeroTax @($exemptDiscount1,$exemptDiscount2)) -Validator kosit -Profile XRECHNUNG -Gross 85
    Assert-AvxExtensions $path $termsXr -Allowances @(10,5) -Net 85 -Category Z -Rate 0 -Reasons @('Rabatt 10%','Rabatt 5%')
    $zeroAmount = $discount1.Clone(); $zeroAmount['UnitPrice']='0'; $zeroAmount['LineAmount']='0'; $zeroAmount['Description']='Rabatt 0%'
    $path = Write-TestInvoice avx_zero_allowance (New-Variant avx_zero_allowance $avxChanges @($zeroAmount))
    Assert-AvxExtensions $path $termsZf
    $zeroDoc = Read-TestXml $path
    Assert-Test ($zeroDoc.DocumentElement.InnerText.Contains('Rabatt 0%')) 'Zero discount note lost'
    $negative = [ordered]@{
        peppol = @{'ExportSettings/ValidationRules'='PEPPOL'}
        unsupported = @{'ExportSettings/Version'='2.6'}
        badtotal = @{'Totals/GrossAmount'='108'}
        discount = @{'Payment/SkontoMat'='1'}
        'no-reference' = @{'Head/DocumentType'='384'}
        'invalid-allowance-flag' = @{'Lines/Line/IsDocumentAllowance'='yes'}
        'positive-allowance' = @{'Lines/Line/IsDocumentAllowance'='true'}
        'reserved-payment-line' = @{'ExportSettings/Format'='XRECHNUNG';'ExportSettings/Profile'='AUTO';'Payment/PaymentTerms'='#SKONTO#TAGE=5#PROZENT=1.00#'}
        'no-exemption-reason' = @{'Taxes/VatRate'='0';'Taxes/TaxAmount'='0';'Totals/TaxAmount'='0';'Totals/GrossAmount'='100';'Lines/Line/VatRate'='0';'Taxes/TaxCategory'='E'}
        'no-tax-category' = @{'Taxes/VatRate'='0';'Taxes/TaxAmount'='0';'Totals/TaxAmount'='0';'Totals/GrossAmount'='100';'Lines/Line/VatRate'='0'}
    }
    foreach ($name in $negative.Keys) {
        $before = [Convert]::ToBase64String([IO.File]::ReadAllBytes($sample))
        Invoke-Cli 3 @((New-Variant $name $negative[$name]),$sample) | Out-Null
        Assert-Test ([Convert]::ToBase64String([IO.File]::ReadAllBytes($sample)) -ceq $before) "$name : existing target changed on failure"
    }
    # Invalid allowances must fail even when other fields are otherwise plausible.
    $missingReason = $discount1.Clone(); $missingReason['Description']=''
    $wrongRate = $discount1.Clone(); $wrongRate['VatRate']='19'
    $wrongAmount = $discount1.Clone(); $wrongAmount['LineAmount']='-9'
    $before = [Convert]::ToBase64String([IO.File]::ReadAllBytes($sample))
    foreach ($case in @(
        (New-Variant bad_allowance_reason $one @($missingReason)),
        (New-Variant bad_allowance_rate $one @($wrongRate)),
        (New-Variant bad_allowance_amount $one @($wrongAmount)),
        (New-Variant bad_allowance_sum $avxChanges @($discount1))
    )) {
        Invoke-Cli 3 @($case,$sample) | Out-Null
        Assert-Test ([Convert]::ToBase64String([IO.File]::ReadAllBytes($sample)) -ceq $before) 'Existing target changed on invalid allowance'
    }
    Assert-Test (-not (Test-Path -LiteralPath (Join-Path $work 'bad.xml'))) 'Unexpected bad.xml'
    foreach ($pattern in @('*.pdf','*.ZUGFERD.OK','.dlpx-*')) {
        Assert-Test (@(Get-ChildItem -LiteralPath $work -Force -Filter $pattern).Count -eq 0) "Unexpected file: $pattern"
    }
    if ($Framework -eq 'net48') {
        foreach ($pattern in @('*.dll','*.exe.config')) { Assert-Test (@(Get-ChildItem -LiteralPath $work -Force -Filter $pattern).Count -eq 0) "Single EXE test: unexpected $pattern" }
    }
    Assert-Test ($manifest.Count -eq 21) 'Incomplete test manifest'
    [IO.File]::WriteAllText($manifestPath, (ConvertTo-Json -InputObject ($manifest.ToArray()) -Depth 4), $utf8)
    Write-Host "$Framework : $($manifest.Count) invoices and negative/CLI tests passed"
} finally { Remove-Item -LiteralPath $work -Recurse -Force }
