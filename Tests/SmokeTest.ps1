#requires -Version 7.0
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('net48','net11.0')][string]$Framework,
    [Parameter(Mandatory)][string]$Binary,
    [Parameter(Mandatory)][string]$Results,
    [Parameter(Mandatory)][string]$Version
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/TestHelpers.ps1"
[Text.Encoding]::RegisterProvider([Text.CodePagesEncodingProvider]::Instance)
$Binary = (Resolve-Path -LiteralPath $Binary).Path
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
    Invoke-Cli -Expected 0 -Arguments (@($Source,$dest) + $Extra) | Out-Null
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
    Assert-Test ($helpText.Contains('--help') -and $helpText.Contains('--log-file')) 'Help incomplete'
    foreach ($arg in @('--help','-h')) { Assert-Test ((Invoke-Cli 0 @($arg)).StdOut -ceq $helpText) "Help differs: $arg" }
    Assert-Test ((Invoke-Cli 0 @('--version')).StdOut.Contains($Version)) 'Wrong version'
    Assert-Test ((Invoke-Cli 0 @('--licenses')).StdOut.Contains('Apache License')) 'License missing'
    Invoke-Cli 2 @('--no-such-option') | Out-Null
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
    Assert-Test ($logText.Contains('Plausibilitätsprüfung')) 'Expected UTF-8 success message missing from log'
    Assert-Test (-not $logText.Contains('FIKTIVER')) 'Private fixture field in log'
    Assert-Test (-not (Test-Path -LiteralPath (Join-Path $work 'PrnDrv.LOG'))) 'PrnDrv.LOG created'
    Invoke-Cli 0 @('sample.transfer.xml','sample.xml','--quiet') | Out-Null
    Assert-Test ((Invoke-Cli 0 @('sample.transfer.xml','quiet.xml','--quiet')).StdOut -ceq '') 'Quiet mode wrote stdout'
    Invoke-Cli 0 @('--verbose','--log-file','custom log.txt','--','sample.transfer.xml','verbose.xml') | Out-Null
    Assert-Test ((Get-Item -LiteralPath (Join-Path $work 'custom log.txt')).Length -gt 0) 'Custom log empty'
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
