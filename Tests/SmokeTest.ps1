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

function Get-FieldText {
    param([Xml.XmlNode]$Node, [string]$Path)
    if ($null -eq $Node) { return '' }
    $field = $Node.SelectSingleNode($Path)
    if ($null -eq $field) { return '' }
    return $field.InnerText.Trim()
}

function Assert-V2Mapping {
    param([Xml.XmlDocument]$Source, [Xml.XmlDocument]$Invoice)
    $sourceRoot = $Source.DocumentElement
    $ns = [Xml.XmlNamespaceManager]::new($Invoice.NameTable)
    $ns.AddNamespace('ram','urn:un:unece:uncefact:data:standard:ReusableAggregateBusinessInformationEntity:100')
    $ns.AddNamespace('rsm','urn:un:unece:uncefact:data:standard:CrossIndustryInvoice:100')
    $agreement = $Invoice.SelectSingleNode('/rsm:CrossIndustryInvoice/rsm:SupplyChainTradeTransaction/ram:ApplicableHeaderTradeAgreement',$ns)
    $header = $Invoice.SelectSingleNode('/rsm:CrossIndustryInvoice/rsm:SupplyChainTradeTransaction/ram:ApplicableHeaderTradeSettlement',$ns)
    foreach ($party in @('Seller','Buyer')) {
        $from = $sourceRoot.SelectSingleNode($party)
        $to = $agreement.SelectSingleNode("ram:${party}TradeParty",$ns)
        $name = Get-FieldText $from 'Name'
        if ($party -eq 'Buyer') { $name = ($name + ' ' + (Get-FieldText $from 'Name2')).Trim() }
        Assert-Test ($to.SelectSingleNode('ram:Name',$ns).InnerText -ceq $name) "$party name mismatch"
        $fieldMap = @{'Street'='ram:PostalTradeAddress/ram:LineOne';'City'='ram:PostalTradeAddress/ram:CityName';'Zip'='ram:PostalTradeAddress/ram:PostcodeCode';'Country'='ram:PostalTradeAddress/ram:CountryID';'ElectronicAddress'='ram:URIUniversalCommunication/ram:URIID';'VatId'='ram:SpecifiedTaxRegistration/ram:ID[@schemeID="VA"]'}
        if ($party -eq 'Seller') {
            $fieldMap['Name2']='ram:SpecifiedLegalOrganization/ram:TradingBusinessName'
            $fieldMap['LegalRegistrationID']='ram:SpecifiedLegalOrganization/ram:ID'
            $fieldMap['LegalInformation']='ram:Description'
            $fieldMap['AddressLine2']='ram:PostalTradeAddress/ram:LineTwo'
            $fieldMap['AddressLine3']='ram:PostalTradeAddress/ram:LineThree'
            $fieldMap['Region']='ram:PostalTradeAddress/ram:CountrySubDivisionName'
            $fieldMap['TaxNo']='ram:SpecifiedTaxRegistration/ram:ID[@schemeID="FC"]'
            $fieldMap['ContactName']='ram:DefinedTradeContact/ram:PersonName'
            $fieldMap['ContactPhone']='ram:DefinedTradeContact/ram:TelephoneUniversalCommunication/ram:CompleteNumber'
            $fieldMap['ContactEMail']='ram:DefinedTradeContact/ram:EmailURIUniversalCommunication/ram:URIID'
            $expectedIds = @($from.SelectNodes('Identifiers/Identifier'))
            $actualIds = @($to.SelectNodes('ram:ID | ram:GlobalID',$ns))
            Assert-Test ($actualIds.Count -eq $expectedIds.Count) 'BT-29 cardinality mismatch'
            foreach ($entry in $expectedIds) {
                $scheme = Get-FieldText $entry 'SchemeID'
                $id = Get-FieldText $entry 'ID'
                $kind = if ($scheme -eq '') { 'ID' } else { 'GlobalID' }
                $matchingIds = @($actualIds | Where-Object { $_.LocalName -ceq $kind -and $_.InnerText -ceq $id -and $_.GetAttribute('schemeID') -ceq $scheme })
                Assert-Test ($matchingIds.Count -eq 1) 'BT-29 ID/scheme association mismatch'
            }
            $registration = $to.SelectSingleNode('ram:SpecifiedLegalOrganization/ram:ID',$ns)
            if ($null -ne $registration) { Assert-Test ($registration.GetAttribute('schemeID') -ceq (Get-FieldText $from 'LegalRegistrationSchemeID')) 'BT-30 scheme mismatch' }
        } else { $fieldMap['CustomerNo']='ram:ID' }
        foreach ($field in $fieldMap.Keys) {
            $expected = Get-FieldText $from $field
            $actual = @($to.SelectNodes($fieldMap[$field],$ns))
            if ($expected -eq '') { Assert-Test ($actual.Count -eq 0) "$party/$field unexpectedly present" }
            else { Assert-Test ($actual.Count -eq 1 -and $actual[0].InnerText -ceq $expected) "$party/$field mismatch" }
        }
        $endpoint = $to.SelectSingleNode('ram:URIUniversalCommunication/ram:URIID',$ns)
        if ($null -ne $endpoint) { Assert-Test ($endpoint.GetAttribute('schemeID') -ceq (Get-FieldText $from 'ElectronicAddressSchemeID')) "$party endpoint scheme mismatch" }
    }
    $payment = $sourceRoot.SelectSingleNode('Payment')
    $code = Get-FieldText $payment 'PaymentMeansCode'
    $means = @($header.SelectNodes('ram:SpecifiedTradeSettlementPaymentMeans',$ns))
    $accounts = @($payment.SelectNodes('BankAccounts/BankAccount'))
    Assert-Test ($means.Count -eq [Math]::Max(1,$accounts.Count)) 'BG-16/17 cardinality mismatch'
    for ($i = 0; $i -lt $means.Count; $i++) {
        Assert-Test ($means[$i].SelectSingleNode('ram:TypeCode',$ns).InnerText -ceq $code) 'BT-81 mismatch'
        $info = $means[$i].SelectSingleNode('ram:Information',$ns)
        $expectedText = if ($i -eq 0) { Get-FieldText $payment 'PaymentMeansText' } else { '' }
        if ($expectedText -eq '') { Assert-Test ($null -eq $info) 'Unexpected BT-82' }
        else { Assert-Test ($null -ne $info -and $info.InnerText -ceq $expectedText) 'BT-82 mismatch' }
        $account = $means[$i].SelectSingleNode('ram:PayeePartyCreditorFinancialAccount',$ns)
        $bank = $means[$i].SelectSingleNode('ram:PayeeSpecifiedCreditorFinancialInstitution',$ns)
        if ($code -eq '10') { Assert-Test ($null -eq $account -and $null -eq $bank) 'Cash contains bank data'; continue }
        $id = $account.SelectSingleNode('ram:IBANID | ram:ProprietaryID',$ns)
        Assert-Test ($id.InnerText -ceq (Get-FieldText $accounts[$i] 'AccountID')) 'BT-84 mismatch'
        if ($code -eq '58') { Assert-Test ($id.LocalName -ceq 'IBANID') 'SEPA requires IBANID' }
        $accountName = $account.SelectSingleNode('ram:AccountName',$ns)
        $expectedName = Get-FieldText $accounts[$i] 'AccountName'
        if ($expectedName -eq '') { Assert-Test ($null -eq $accountName) 'Invented BT-85' }
        else { Assert-Test ($null -ne $accountName -and $accountName.InnerText -ceq $expectedName) 'BT-85 mismatch' }
        $expectedBic = Get-FieldText $accounts[$i] 'BIC'
        if ($expectedBic -eq '') { Assert-Test ($null -eq $bank) 'Invented BIC' }
        else { Assert-Test ($bank.SelectSingleNode('ram:BICID',$ns).InnerText -ceq $expectedBic -and $null -eq $bank.SelectSingleNode('ram:Name',$ns)) 'BT-86 mismatch or bank-name substitution' }
    }
    $original = Get-FieldText $sourceRoot 'Head/OriginalInvoiceNo'
    $refs = @($header.SelectNodes('ram:InvoiceReferencedDocument',$ns))
    if ($original -eq '') { Assert-Test ($refs.Count -eq 0) 'Invented original invoice reference' }
    else {
        Assert-Test ($refs.Count -eq 1 -and $refs[0].SelectSingleNode('ram:IssuerAssignedID',$ns).InnerText -ceq $original) 'BT-25 mismatch'
        $date = Get-FieldText $sourceRoot 'Head/OriginalInvoiceDate'
        $actualDate = $refs[0].SelectSingleNode('ram:FormattedIssueDateTime/*',$ns)
        if ($date -eq '') { Assert-Test ($null -eq $actualDate) 'Invented BT-26' }
        else { Assert-Test ($actualDate.InnerText -ceq $date.Replace('-','') -and $actualDate.GetAttribute('format') -ceq '102') 'BT-26 mismatch' }
    }
    $expectedComments = @($sourceRoot.SelectNodes('Meta/InvoiceComments/Comment') | Where-Object { -not [string]::IsNullOrWhiteSpace($_.InnerText) } | ForEach-Object { $_.InnerText })
    $actualComments = @($Invoice.ChildNodes | Where-Object { $_ -is [Xml.XmlComment] } | ForEach-Object { $_.Value })
    if ($expectedComments.Count -gt 0) {
        Assert-Test ($actualComments.Count -eq ($expectedComments.Count + 2)) 'Wrong comment count'
        for ($i=0; $i -lt $expectedComments.Count; $i++) { Assert-Test ($actualComments[$i] -ceq $expectedComments[$i]) 'Belegkommentar changed/reordered' }
        Assert-Test ($actualComments[-2] -ceq $identity) 'Wrong comment build identity'
        $format = (Get-FieldText $sourceRoot 'ExportSettings/Format').ToUpperInvariant()
        $profile = (Get-FieldText $sourceRoot 'ExportSettings/Profile').ToUpperInvariant()
        $version = (Get-FieldText $sourceRoot 'ExportSettings/Version').ToUpperInvariant()
        if ($format -in @('','AUTO')) { $format='ZUGFERD' }
        if ($profile -in @('','AUTO')) { $profile=if ($format -eq 'XRECHNUNG') {'XRECHNUNG'} else {'EN16931'} }
        if ($version -in @('','AUTO')) { $version=if ($format -eq 'XRECHNUNG') {'3.0'} else {'2.3'} }
        Assert-Test ($actualComments[-1] -ceq "ExportSettings: $format/$profile/$version") 'Wrong resolved profile comment'
        Assert-Test (@($Invoice.DocumentElement.SelectNodes('.//comment()')).Count -eq 0) 'Comments inserted inside CII'
    } else {
        Assert-Test (@($actualComments | Where-Object { $_ -ceq $identity -or $_ -like 'ExportSettings: *' }).Count -eq 0) 'No released comments, but converter comments present'
    }
    Assert-Test (-not ($actualComments -contains 'PRIVATE-MARKER')) 'Private XML comment copied'
}

function Add-V2Details {
    param([Xml.XmlDocument]$Doc, [int]$Comments = 2)
    $seller = $Doc.DocumentElement.SelectSingleNode('Seller')
    $payment = $Doc.DocumentElement.SelectSingleNode('Payment')
    foreach ($item in @(
        @($seller,'Name2','Muster Handel'), @($seller,'LegalRegistrationID','123456782'), @($seller,'LegalRegistrationSchemeID','0002'),
        @($seller,'LegalInformation','Geschäftsführung: Muster'), @($seller,'AddressLine2','Gebäude A'), @($seller,'AddressLine3','2. OG'),
        @($seller,'Region','Baden-Württemberg'), @($seller,'TaxNo','123/456/78901'), @($payment,'PaymentMeansText','SEPA-Überweisung')
    )) {
        $field = $item[0].SelectSingleNode($item[1])
        if ($null -eq $field) { $field=$Doc.CreateElement($item[1]); [void]$item[0].AppendChild($field) }
        $field.InnerText=$item[2]
    }
    $ids = $Doc.CreateElement('Identifiers')
    $ids.InnerXml='<Identifier><ID>4000000000006</ID><SchemeID>0088</SchemeID></Identifier><Identifier><ID>123456789</ID><SchemeID>0060</SchemeID></Identifier>'
    [void]$seller.AppendChild($ids)
    $accounts = $payment.SelectSingleNode('BankAccounts')
    $accounts.SelectSingleNode('BankAccount/AccountName').InnerText='Musterkonto A'
    $second = $Doc.CreateElement('BankAccount')
    $second.InnerXml='<AccountID>DE12500105170648489890</AccountID><AccountName>Musterkonto B</AccountName><BIC>INGDDEFFXXX</BIC>'
    [void]$accounts.AppendChild($second)
    $Doc.DocumentElement.SelectSingleNode('Buyer/ElectronicAddress').InnerText='4000000000013'
    $Doc.DocumentElement.SelectSingleNode('Buyer/ElectronicAddressSchemeID').InnerText='0088'
    $meta=$Doc.DocumentElement.SelectSingleNode('Meta')
    $group=$Doc.CreateElement('InvoiceComments')
    if ($Comments -gt 0) {
        $c=$Doc.CreateElement('Comment'); $c.InnerText='DeLaPro – Prüfung & <Test>'; [void]$group.AppendChild($c)
    }
    if ($Comments -gt 1) {
        $c=$Doc.CreateElement('Comment'); $c.InnerText='Transferformat: 2.0'; [void]$group.AppendChild($c)
    }
    [void]$meta.AppendChild($group)
    [void]$seller.AppendChild($Doc.CreateComment('PRIVATE-MARKER'))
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
        'EXTENSION' {
            Assert-Test ($guid -ceq 'urn:cen.eu:en16931:2017#compliant#urn:xeinkauf.de:kosit:xrechnung_3.0#conformant#urn:xeinkauf.de:kosit:extension:xrechnung_3.0') "$Name : wrong XRechnung Extension guideline"
            if ($Gross -gt 0 -and -not $NoSkonto) { Assert-Test ($text.Contains('#SKONTO#')) "$Name : missing Extension Skonto" }
        }
        'XRECHNUNG' {
            Assert-Test ($guid -ceq 'urn:cen.eu:en16931:2017#compliant#urn:xeinkauf.de:kosit:xrechnung_3.0') "$Name : wrong XRechnung guideline"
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
    Assert-V2Mapping (Read-TestXml $Source) $doc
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

function New-AttachmentVariant {
    param([string]$Name, [string]$Profile = 'XRECHNUNG', [string]$Mode = 'NONE', [object[]]$Documents = @(), [string]$Format = 'XRECHNUNG', [string]$Version = 'AUTO')
    $path = New-Variant $Name @{'ExportSettings/Format'=$Format;'ExportSettings/Profile'=$Profile;'ExportSettings/Version'=$Version;'ExportSettings/TransferAttachment'=$Mode}
    $doc = Read-TestXml $path
    if ($Documents.Count -gt 0) {
        $section = $doc.CreateElement('Attachments')
        foreach ($fields in $Documents) {
            $node = $doc.CreateElement('Attachment')
            foreach ($key in $fields.Keys) {
                $field = $doc.CreateElement($key)
                $field.InnerText = [string]$fields[$key]
                [void]$node.AppendChild($field)
            }
            [void]$section.AppendChild($node)
        }
        [void]$doc.DocumentElement.AppendChild($section)
    }
    $doc.Save($path)
    return $path
}

function Get-BytesSha256 {
    param([byte[]]$Data)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return [Convert]::ToBase64String($sha.ComputeHash($Data)) } finally { $sha.Dispose() }
}

function Get-AttachmentNodes {
    param([Xml.XmlDocument]$Doc)
    $ns = [Xml.XmlNamespaceManager]::new($Doc.NameTable)
    $ns.AddNamespace('rsm','urn:un:unece:uncefact:data:standard:CrossIndustryInvoice:100')
    $ns.AddNamespace('ram','urn:un:unece:uncefact:data:standard:ReusableAggregateBusinessInformationEntity:100')
    $Doc.SelectNodes('/rsm:CrossIndustryInvoice/rsm:SupplyChainTradeTransaction/ram:ApplicableHeaderTradeAgreement/ram:AdditionalReferencedDocument[ram:TypeCode="916"]', $ns) | ForEach-Object { ,$_ }
}

function Assert-Attachments {
    param([string]$Path, [object[]]$Documents, [string]$Source = '', [switch]$Sanitized)
    $doc = Read-TestXml $Path
    $nodes = @(Get-AttachmentNodes $doc)
    $expectedCount = $Documents.Count + [int]($Source -ne '' -or $Sanitized)
    Assert-Test ($nodes.Count -eq $expectedCount) 'BG-24 count mismatch'
    for ($i = 0; $i -lt $Documents.Count; $i++) {
        $expected = $Documents[$i]
        $node = $nodes[$i]
        $binary = $node.SelectSingleNode('./*[local-name()="AttachmentBinaryObject"]')
        Assert-Test ($null -ne $binary -and $binary.NamespaceURI -eq $node.NamespaceURI) 'BT-125 missing'
        Assert-Test ($node.SelectSingleNode('./*[local-name()="IssuerAssignedID"]').InnerText -ceq $expected.IssuerAssignedID) 'BT-122 mismatch'
        $name = $node.SelectSingleNode('./*[local-name()="Name"]')
        if ($expected.Contains('Name') -and $expected.Name -ne '') {
            Assert-Test ($null -ne $name -and $name.InnerText -ceq $expected.Name) 'BT-123 mismatch'
        } else { Assert-Test ($null -eq $name) 'Unexpected BT-123' }
        $expectedName = if ($expected.Contains('FileName')) { $expected.FileName } else { ($expected.FilePath -split '/')[-1] }
        Assert-Test ($binary.GetAttribute('filename') -ceq $expectedName -and $binary.GetAttribute('mimeCode') -ceq $expected.MimeCode) 'BT-125 attributes mismatch'
        $expectedBytes = [IO.File]::ReadAllBytes((Join-Path $work $expected.FilePath))
        $decoded = [Convert]::FromBase64String($binary.InnerText)
        Assert-Test ((Get-BytesSha256 $decoded) -ceq (Get-BytesSha256 $expectedBytes)) 'Attachment SHA-256 mismatch'
        Assert-Test ($decoded.Length -eq $expectedBytes.Length) 'Attachment byte count mismatch'
    }
    if ($Source -ne '' -or $Sanitized) {
        $node = $nodes[$nodes.Count - 1]
        $binary = $node.SelectSingleNode('./*[local-name()="AttachmentBinaryObject"]')
        Assert-Test ($node.SelectSingleNode('./*[local-name()="IssuerAssignedID"]').InnerText -ceq 'DLP-TRANSFER-XML' -and $binary.GetAttribute('mimeCode') -ceq 'application/xml' -and $binary.GetAttribute('filename') -ceq 'source.transfer.xml') 'Wrong transfer attachment metadata'
        $decoded = [Convert]::FromBase64String($binary.InnerText)
        if ($Source -ne '') {
            Assert-Test ((Get-BytesSha256 $decoded) -ceq (Get-BytesSha256 ([IO.File]::ReadAllBytes($Source)))) 'Original transfer SHA-256 mismatch'
        } else {
            $sanitizedPath = Join-Path $work 'sanitized-source.transfer.xml'
            [IO.File]::WriteAllBytes($sanitizedPath,$decoded)
            Assert-Test (-not (Test-Utf8Bom $decoded)) 'Sanitized transfer unexpectedly has BOM'
            $text = Read-StrictUtf8 $decoded
            $san = Read-TestXml $sanitizedPath
            Assert-Test ($san.DocumentElement.Name -ceq 'DelaproInvoiceTransfer' -and $san.DocumentElement.GetAttribute('version') -ceq '2.0') 'Sanitized transfer root mismatch'
            Assert-Test ($san.DocumentElement.SelectSingleNode('ExportSettings/TransferAttachment').InnerText -ceq 'NONE') 'Sanitized transfer recursively embeds itself'
            foreach ($field in @('Patient','Meta','Head/OrderNo','Head/OrderPart','Head/OrderDate','Payment/IBAN','Payment/BIC','Lines/Line/Private','Lines/Line/PriceType','Lines/Line/PosNo','Lines/Line/Charge','Seller/UnknownPrivateField')) {
                Assert-Test ($null -eq $san.DocumentElement.SelectSingleNode($field)) "Sanitized transfer retained $field"
            }
            foreach ($marker in @('FIKTIVER PATIENT','FIKTIVER BEHANDLER','DE001234','PRIVATE-MARKER')) {
                Assert-Test (-not $text.Contains($marker)) 'Sanitized transfer retained private marker'
            }
            Assert-Test ($san.DocumentElement.SelectSingleNode('Lines/Line/Description').InnerText -ceq $baseline.DocumentElement.SelectSingleNode('Lines/Line/Description').InnerText) 'Sanitized transfer lost required description'
            # Reconstruct the sanitized source in a fresh directory using the embedded public filenames.
            $replayDir = Join-Path $work 'sanitized-replay'
            [void][IO.Directory]::CreateDirectory($replayDir)
            $replaySource = Join-Path $replayDir 'source.transfer.xml'
            [IO.File]::WriteAllBytes($replaySource,$decoded)
            $refs = @($san.DocumentElement.SelectNodes('Attachments/Attachment'))
            Assert-Test ($refs.Count -eq $Documents.Count) 'Sanitized transfer lost attachment references'
            for ($i = 0; $i -lt $refs.Count; $i++) {
                $b = $nodes[$i].SelectSingleNode('./*[local-name()="AttachmentBinaryObject"]')
                Assert-Test ($refs[$i].SelectSingleNode('FilePath').InnerText -ceq $b.GetAttribute('filename')) 'Sanitized path not public filename'
                Assert-Test ($refs[$i].SelectSingleNode('IssuerAssignedID').InnerText -ceq $nodes[$i].SelectSingleNode('./*[local-name()="IssuerAssignedID"]').InnerText) 'Sanitized reference mismatch'
                [IO.File]::WriteAllBytes((Join-Path $replayDir ($b.GetAttribute('filename'))),[Convert]::FromBase64String($b.InnerText))
            }
            $reproduced = Join-Path $replayDir 'reproduced.xml'
            Invoke-Cli 0 @($replaySource,$reproduced) | Out-Null
            $again = Read-TestXml $reproduced
            Assert-Test (@($san.DocumentElement.SelectNodes('Seller/Identifiers/Identifier')).Count -eq 2) 'SANITIZED lost seller IDs'
            Assert-Test (@($san.DocumentElement.SelectNodes('Payment/BankAccounts/BankAccount')).Count -eq 2) 'SANITIZED lost bank accounts'
            Assert-V2Mapping $san $again
            # Compare the sanitized replay to the original public CII groups, not only to its own input.
            Assert-Test ($again.SelectSingleNode('//*[local-name()="SellerTradeParty"]').InnerXml -ceq $doc.SelectSingleNode('//*[local-name()="SellerTradeParty"]').InnerXml) 'SANITIZED replay changed seller'
            $beforePayment=@($doc.SelectNodes('//*[local-name()="SpecifiedTradeSettlementPaymentMeans"]') | ForEach-Object { $_.InnerXml })
            $afterPayment=@($again.SelectNodes('//*[local-name()="SpecifiedTradeSettlementPaymentMeans"]') | ForEach-Object { $_.InnerXml })
            Assert-Test (($beforePayment -join "`n") -ceq ($afterPayment -join "`n")) 'SANITIZED replay changed payment means'

            $replayed = @(Get-AttachmentNodes $again)
            Assert-Test ($replayed.Count -eq $Documents.Count) 'Replayed sanitized transfer embedded itself or lost attachments'
            for ($i = 0; $i -lt $replayed.Count; $i++) {
                $beforeBytes = [Convert]::FromBase64String($nodes[$i].SelectSingleNode('./*[local-name()="AttachmentBinaryObject"]').InnerText)
                $afterBytes = [Convert]::FromBase64String($replayed[$i].SelectSingleNode('./*[local-name()="AttachmentBinaryObject"]').InnerText)
                Assert-Test ((Get-BytesSha256 $beforeBytes) -ceq (Get-BytesSha256 $afterBytes)) 'Replayed sanitized attachment hash mismatch'
            }
            Assert-Test ($again.DocumentElement.SelectSingleNode('.//*[local-name()="GrandTotalAmount"]').InnerText -eq $doc.DocumentElement.SelectSingleNode('.//*[local-name()="GrandTotalAmount"]').InnerText) 'Sanitized replay changed total'
        }
    }
}

function Add-KositNegative {
    param([string]$Name, [string]$Source, [string]$Profile, [string]$Rule, [switch]$Downgrade)
    $doc = Read-TestXml $Source
    if ($Downgrade) {
        $doc.DocumentElement.SelectSingleNode('.//*[local-name()="GuidelineSpecifiedDocumentContextParameter"]/*[local-name()="ID"]').InnerText = $standardGuideline
    } else {
        $nodes = @(Get-AttachmentNodes $doc)
        $nodes[0].SelectSingleNode('./*[local-name()="AttachmentBinaryObject"]').SetAttribute('mimeCode','application/octet-stream')
    }
    $doc.Save((Join-Path $Results "$Name.xml"))
    $manifest.Add([ordered]@{file="$Name.xml";validator='kosit';profile=$Profile;expectedRule=$Rule})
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
    Assert-Test ($helpText.Contains('DelaproInvoiceTransfer version=2.0') -and $helpText.Contains('--help') -and $helpText.Contains('--log-file') -and $helpText.Contains('--export-licenses') -and $helpText.Contains('--mock') -and $helpText.Contains('--mock-exitcode') -and $helpText.Contains('DLPXRECHNUNG_ALLOW_MOCK')) 'Help incomplete'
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
        [IO.File]::WriteAllText($missingSection, '<DelaproInvoiceTransfer version="2.0"><ExportSettings/></DelaproInvoiceTransfer>', $utf8)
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
    # Supplied AVX fixture: exact Windows-1252/CRLF source, mapping only, not a validation claim.
    $supplied = Join-Path $PSScriptRoot 'AVX_Transfer_2_0_Beispiel.xml'
    $suppliedOutput = Join-Path $work 'supplied_avx2.xml'
    Invoke-Cli 0 @($supplied,$suppliedOutput) | Out-Null
    Assert-V2Mapping (Read-TestXml $supplied) (Read-TestXml $suppliedOutput)
    # Full V2 header, all supported profile/version pairs; vary the number of comments.
    $v2Profiles = @(
        @{Name='v2_zf20';Format='ZUGFERD';Profile='EN16931';Version='2.0';Validator='mustang';Comments=0}
        @{Name='v2_zf23';Format='ZUGFERD';Profile='EN16931';Version='2.3';Validator='mustang';Comments=1}
        @{Name='v2_extended20';Format='ZUGFERD';Profile='EXTENDED';Version='2.0';Validator='mustang';Comments=2}
        @{Name='v2_extended23';Format='ZUGFERD';Profile='EXTENDED';Version='2.3';Validator='mustang';Comments=2}
        @{Name='v2_hybrid_xr';Format='ZUGFERD';Profile='XRECHNUNG';Version='2.3';Validator='kosit';Comments=1}
        @{Name='v2_xr';Format='XRECHNUNG';Profile='XRECHNUNG';Version='3.0';Validator='kosit';Comments=2}
        @{Name='v2_extension';Format='XRECHNUNG';Profile='EXTENSION';Version='3.0';Validator='kosit';Comments=2}
    )
    foreach ($case in $v2Profiles) {
        $path = New-Variant $case.Name @{'ExportSettings/Format'=$case.Format;'ExportSettings/Profile'=$case.Profile;'ExportSettings/Version'=$case.Version}
        $doc = Read-TestXml $path
        Add-V2Details $doc $case.Comments
        $doc.Save($path)
        Write-TestInvoice $case.Name $path -Validator $case.Validator -Profile $case.Profile | Out-Null
    }
    # Stichtagsbezogene Daten kommen bereits fertig von AVX. Separate invoices must not mix accounts/addresses.
    $cash = New-Variant v2_cash @{'Payment/PaymentMeansCode'='10';'Payment/PaymentMeansText'='Barzahlung'}
    $cashDoc=Read-TestXml $cash
    $pay=$cashDoc.DocumentElement.SelectSingleNode('Payment'); [void]$pay.RemoveChild($pay.SelectSingleNode('BankAccounts')); $cashDoc.Save($cash)
    Write-TestInvoice v2_cash $cash | Out-Null
    $bank30 = New-Variant v2_bank30 @{'Payment/PaymentMeansCode'='30';'Payment/PaymentMeansText'='Überweisung';'Payment/BankAccounts/BankAccount/AccountID'='123456789';'Payment/BankAccounts/BankAccount/AccountName'='';'Payment/BankAccounts/BankAccount/BIC'='';'Head/InvoiceDate'='2026-12-25';'Seller/Street'='Musterstraße 2'}
    $bank30Doc=Read-TestXml $bank30; $bank30Doc.Save($bank30)
    $out30 = Write-TestInvoice v2_bank30 $bank30
    Assert-Test ($null -ne (Read-TestXml $out30).SelectSingleNode('//*[local-name()="PayeePartyCreditorFinancialAccount"]/*[local-name()="ProprietaryID"]')) 'Non-IBAN account must use ProprietaryID'
    Write-TestInvoice v2_credit_independent (New-Variant v2_credit_independent @{'Head/DocumentType'='381'}) -Kind 381 | Out-Null
    # An explicit empty endpoint pair is allowed outside XRechnung; no empty CII values.
    Write-TestInvoice v2_optional (New-Variant v2_optional @{'Seller/ElectronicAddress'='';'Seller/ElectronicAddressSchemeID'='';'Buyer/ElectronicAddress'='';'Buyer/ElectronicAddressSchemeID'='';'Seller/ContactEMail'='';'Seller/ContactName'='';'Seller/ContactPhone'=''}) | Out-Null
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
    # BG-24 / Extension: independent binary fixtures, no real invoice or patient data.
    $standardGuideline = 'urn:cen.eu:en16931:2017#compliant#urn:xeinkauf.de:kosit:xrechnung_3.0'
    $mimes = [ordered]@{'invoice.pdf'='application/pdf';'image.png'='image/png';'photo.jpg'='image/jpeg';'table.csv'='text/csv';'table.xlsx'='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';'table.ods'='application/vnd.oasis.opendocument.spreadsheet';'extra.xml'='application/xml'}
    $attachmentDir = Join-Path $work 'Anlagen'
    [void][IO.Directory]::CreateDirectory($attachmentDir)
    $documents = @(
        foreach ($filename in $mimes.Keys) {
            [IO.File]::Copy((Join-Path $PSScriptRoot "AttachmentFixtures/$filename"),(Join-Path $attachmentDir $filename))
            $fields = @{IssuerAssignedID="DOC-$filename";MimeCode=$mimes[$filename];FilePath="Anlagen/$filename"}
            if ($filename -eq 'invoice.pdf') { $fields['Name']='Originalbeleg & Prüfung <Test>'; $fields['FileName']='Rechnung.pdf' }
            $fields
        }
    )
    $regular = @($documents | Where-Object { $_.MimeCode -ne 'application/xml' })
    $xmlOnly = @($documents | Where-Object { $_.MimeCode -eq 'application/xml' })
    $standardFile = Write-TestInvoice xr_attachments (New-AttachmentVariant xr_attachments -Documents $regular) -Validator kosit -Profile XRECHNUNG
    Assert-Attachments $standardFile $regular
    $noFiles = Write-TestInvoice xr_extension_none (New-AttachmentVariant xr_extension_none -Profile EXTENSION) -Validator kosit -Profile EXTENSION
    Assert-Attachments $noFiles @()
    $extensionFile = Write-TestInvoice xr_extension_attachments (New-AttachmentVariant xr_extension_attachments -Profile EXTENSION -Version '3.0' -Documents $documents) -Validator kosit -Profile EXTENSION
    Assert-Attachments $extensionFile $documents
    # ORIGINAL must preserve even the input's legacy encoding and CRLF, not just parsed XML.
    $originalSource = Join-Path $work 'xr_extension_original.transfer.xml'
    $cp1252 = [Text.Encoding]::GetEncoding(1252)
    $originalText = $cp1252.GetString([IO.File]::ReadAllBytes($fixture)).Replace('<Format>ZUGFERD</Format>','<Format>XRECHNUNG</Format>').Replace('<Profile>EN16931</Profile>','<Profile>EXTENSION</Profile>').Replace('</ExportSettings>',"  <TransferAttachment>ORIGINAL</TransferAttachment>`r`n  </ExportSettings>")
    $originalDocuments = @($regular[0],$xmlOnly[0])
    $originalText = $originalText.Replace('</DelaproInvoiceTransfer>',("<Attachments>`r`n" +
        '<Attachment><IssuerAssignedID>DOC-invoice.pdf</IssuerAssignedID><Name>Originalbeleg &amp; Prüfung &lt;Test&gt;</Name><MimeCode>application/pdf</MimeCode><FileName>Rechnung.pdf</FileName><FilePath>Anlagen/invoice.pdf</FilePath></Attachment>' + "`r`n" +
        '<Attachment><IssuerAssignedID>DOC-extra.xml</IssuerAssignedID><MimeCode>application/xml</MimeCode><FilePath>Anlagen/extra.xml</FilePath></Attachment>' + "`r`n</Attachments>`r`n</DelaproInvoiceTransfer>"))
    [IO.File]::WriteAllBytes($originalSource,$cp1252.GetBytes($originalText))
    $originalDoc = Read-TestXml $originalSource
    Add-V2Details $originalDoc 2
    $originalSettings=[Xml.XmlWriterSettings]::new(); $originalSettings.Encoding=$cp1252; $originalSettings.Indent=$true; $originalSettings.NewLineChars="`r`n"
    $originalWriter=[Xml.XmlWriter]::Create($originalSource,$originalSettings)
    try { $originalDoc.Save($originalWriter) } finally { $originalWriter.Dispose() }
    $originalFile = Write-TestInvoice xr_extension_original $originalSource -Validator kosit -Profile EXTENSION
    Assert-Attachments $originalFile $originalDocuments -Source $originalSource
    $originalNodes = @(Get-AttachmentNodes (Read-TestXml $originalFile))
    $originalReplayDir = Join-Path $work 'original-replay'
    [void][IO.Directory]::CreateDirectory((Join-Path $originalReplayDir 'Anlagen'))
    $originalReplaySource = Join-Path $originalReplayDir 'source.transfer.xml'
    [IO.File]::WriteAllBytes($originalReplaySource,[Convert]::FromBase64String($originalNodes[2].SelectSingleNode('./*[local-name()="AttachmentBinaryObject"]').InnerText))
    $originalRefs = @((Read-TestXml $originalReplaySource).DocumentElement.SelectNodes('Attachments/Attachment'))
    for ($i = 0; $i -lt $originalRefs.Count; $i++) {
        $ref = $originalRefs[$i]
        $match = @($originalNodes | Where-Object { $_.SelectSingleNode('./*[local-name()="IssuerAssignedID"]').InnerText -ceq $ref.SelectSingleNode('IssuerAssignedID').InnerText })
        Assert-Test ($match.Count -eq 1) 'Original replay reference ambiguous'
        [IO.File]::WriteAllBytes((Join-Path $originalReplayDir ($ref.SelectSingleNode('FilePath').InnerText)),[Convert]::FromBase64String($match[0].SelectSingleNode('./*[local-name()="AttachmentBinaryObject"]').InnerText))
    }
    $originalReplayOutput = Join-Path $originalReplayDir 'reproduced.xml'
    Invoke-Cli 0 @($originalReplaySource,$originalReplayOutput) | Out-Null
    Assert-Attachments $originalReplayOutput $originalDocuments -Source $originalReplaySource
    Assert-V2Mapping (Read-TestXml $originalReplaySource) (Read-TestXml $originalReplayOutput)
    $sanSource = New-AttachmentVariant xr_extension_sanitized -Profile EXTENSION -Mode SANITIZED -Documents @($regular[0],$xmlOnly[0])
    $sanInput = Read-TestXml $sanSource
    Add-V2Details $sanInput 2
    $sellerNode = $sanInput.DocumentElement.SelectSingleNode('Seller')
    $unknown = $sanInput.CreateElement('UnknownPrivateField'); $unknown.InnerText = 'PRIVATE-MARKER'; [void]$sellerNode.AppendChild($unknown)
    $sellerNode.SetAttribute('internal','PRIVATE-MARKER'); [void]$sellerNode.AppendChild($sanInput.CreateComment('PRIVATE-MARKER'))
    $privateId = $sanInput.CreateElement('InternalBtvID'); $privateId.InnerText='PRIVATE-MARKER'; [void]$sellerNode.SelectSingleNode('Identifiers/Identifier').AppendChild($privateId)
    $privateBank = $sanInput.CreateElement('ParentID'); $privateBank.InnerText='PRIVATE-MARKER'; [void]$sanInput.DocumentElement.SelectSingleNode('Payment/BankAccounts/BankAccount').AppendChild($privateBank)
    $sanInput.Save($sanSource)
    $sanFile = Write-TestInvoice xr_extension_sanitized $sanSource -Validator kosit -Profile EXTENSION
    Assert-Attachments $sanFile @($regular[0],$xmlOnly[0]) -Sanitized
    # Direct KoSIT negatives: bypass converter rejection deliberately, preserving the rest of the valid CII.
    Add-KositNegative xr_invalid_xml_mime $extensionFile XRECHNUNG BR-CL-24 -Downgrade
    Add-KositNegative xr_extension_invalid_mime $extensionFile EXTENSION BR-DEX-01
    # Converter must reject bad inputs with exit 3 and preserve existing targets.
    $badMime = $regular[0].Clone(); $badMime['MimeCode']='application/octet-stream'
    $badBase64 = $regular[0].Clone(); $badBase64['ContentBase64']='not supported'
    $emptyPath = $regular[0].Clone(); $emptyPath['FilePath']=''
    $traversal = $regular[0].Clone(); $traversal['FilePath']='../private.pdf'
    $absolute = $regular[0].Clone(); $absolute['FilePath']=[IO.Path]::GetFullPath((Join-Path $attachmentDir 'invoice.pdf'))
    $unc = $regular[0].Clone(); $unc['FilePath']='//server/share/file.pdf'
    $device = $regular[0].Clone(); $device['FilePath']='Anlagen/CON.pdf'
    $self = $xmlOnly[0].Clone(); $self['FilePath']='xr_self.transfer.xml'
    $duplicatePath = $regular[0].Clone(); $duplicatePath['IssuerAssignedID']='SECOND'; $duplicatePath['FileName']='other.pdf'
    $emptyFile = $regular[0].Clone(); $emptyFile['FilePath']='Anlagen/empty.pdf'
    [IO.File]::WriteAllBytes((Join-Path $work $emptyFile.FilePath),[byte[]]::new(0))
    $badPath = $regular[0].Clone(); $badPath['FileName']='..\private.pdf'
    $duplicateName = $regular[1].Clone(); $duplicateName['FileName']=$regular[0].FileName.ToUpperInvariant()
    $duplicateId = $regular[1].Clone(); $duplicateId['IssuerAssignedID']=$regular[0].IssuerAssignedID
    $reservedId = $regular[0].Clone(); $reservedId['IssuerAssignedID']='DLP-TRANSFER-XML'
    $badXml = $xmlOnly[0].Clone(); $badXml['FilePath']='Anlagen/bad.xml'
    [IO.File]::WriteAllText((Join-Path $work $badXml.FilePath),'<!DOCTYPE a [<!ENTITY x SYSTEM "file:///does-not-exist">]><a>&x;</a>',$utf8)
    $missingId = $regular[0].Clone(); [void]$missingId.Remove('IssuerAssignedID')
    $unknownField = $regular[0].Clone(); $unknownField['Path']='secret.pdf'
    $badTarget = Join-Path $work 'attachment-negative.xml'
    [IO.File]::WriteAllText($badTarget,'existing target',$utf8)
    $targetHash = Get-BytesSha256 ([IO.File]::ReadAllBytes($badTarget))
    $many = @(foreach ($i in 1..65) {
        $entry = $regular[0].Clone(); $entry['IssuerAssignedID'] = "LIMIT-$i"; $entry['FileName'] = "limit-$i.pdf"; $entry['FilePath'] = "Anlagen/limit-$i.pdf"
        [IO.File]::Copy((Join-Path $work $regular[0].FilePath),(Join-Path $work $entry.FilePath)); $entry
    })
    $oversize = $regular[0].Clone(); $oversize['FilePath']='Anlagen/oversize.pdf'
    $large = [IO.File]::Create((Join-Path $work $oversize.FilePath))
    try { $large.SetLength(16777217) } finally { $large.Dispose() }
    $invalidAttachments = @(
        (New-AttachmentVariant xr_too_many -Documents $many),
        (New-AttachmentVariant xr_too_large -Documents @($oversize)),
        (New-AttachmentVariant xr_bad_mime -Documents @($badMime)),
        (New-AttachmentVariant xr_bad_base64 -Documents @($badBase64)),
        (New-AttachmentVariant xr_empty_path -Documents @($emptyPath)),
        (New-AttachmentVariant xr_traversal -Documents @($traversal)),
        (New-AttachmentVariant xr_absolute -Documents @($absolute)),
        (New-AttachmentVariant xr_unc -Documents @($unc)),
        (New-AttachmentVariant xr_device -Documents @($device)),
        (New-AttachmentVariant xr_self -Profile EXTENSION -Documents @($self)),
        (New-AttachmentVariant xr_duplicate_path -Documents @($regular[0],$duplicatePath)),
        (New-AttachmentVariant xr_empty_file -Documents @($emptyFile)),
        (New-AttachmentVariant xr_bad_path -Documents @($badPath)),
        (New-AttachmentVariant xr_duplicate_name -Documents @($regular[0],$duplicateName)),
        (New-AttachmentVariant xr_duplicate_id -Documents @($regular[0],$duplicateId)),
        (New-AttachmentVariant xr_reserved_id -Documents @($reservedId)),
        (New-AttachmentVariant xr_missing_id -Documents @($missingId)),
        (New-AttachmentVariant xr_unknown_field -Documents @($unknownField)),
        (New-AttachmentVariant xr_xml_in_cius -Documents $xmlOnly),
        (New-AttachmentVariant xr_original_in_cius -Mode ORIGINAL),
        (New-AttachmentVariant xr_sanitized_in_cius -Mode SANITIZED),
        (New-AttachmentVariant xr_invalid_mode -Profile EXTENSION -Mode AUTO),
        (New-AttachmentVariant xr_xml_dtd -Profile EXTENSION -Documents @($badXml)),
        (New-AttachmentVariant zf_extension -Profile EXTENSION -Format ZUGFERD),
        (New-AttachmentVariant zf_attachments -Profile EN16931 -Format ZUGFERD -Documents @($regular[0])),
        (New-Variant xr_extension_bad_version @{'ExportSettings/Format'='XRECHNUNG';'ExportSettings/Profile'='EXTENSION';'ExportSettings/Version'='2.3'})
    )
    foreach ($case in $invalidAttachments) {
        Invoke-Cli 3 @($case,$badTarget) | Out-Null
        Assert-Test ((Get-BytesSha256 ([IO.File]::ReadAllBytes($badTarget))) -ceq $targetHash) 'Invalid attachment changed existing output'
        $missingTarget = Join-Path $work 'attachment-must-not-exist.xml'
        Invoke-Cli 3 @($case,$missingTarget) | Out-Null
        Assert-Test (-not (Test-Path -LiteralPath $missingTarget)) 'Invalid attachment created output'
    }
    $outputCollision = $xmlOnly[0].Clone(); $outputCollision['FilePath']='attachment-negative.xml'
    $collisionCase = New-AttachmentVariant xr_output_collision -Profile EXTENSION -Documents @($outputCollision)
    Invoke-Cli 3 @($collisionCase,$badTarget) | Out-Null
    Assert-Test ((Get-BytesSha256 ([IO.File]::ReadAllBytes($badTarget))) -ceq $targetHash) 'Output attachment collision changed target'
    $missing = $regular[0].Clone(); $missing['FilePath']='Anlagen/does-not-exist.pdf'
    $missingCase = New-AttachmentVariant xr_missing_file -Documents @($missing)
    Invoke-Cli 4 @($missingCase,$badTarget) | Out-Null
    Assert-Test ((Get-BytesSha256 ([IO.File]::ReadAllBytes($badTarget))) -ceq $targetHash) 'Missing attachment changed existing output'
    Invoke-Cli 4 @($missingCase,$missingTarget) | Out-Null
    Assert-Test (-not (Test-Path -LiteralPath $missingTarget)) 'Missing attachment created output'
    # Linux CI can create a symlink without Windows privilege requirements.
    if (-not $IsWindows) {
        $linked = $regular[0].Clone(); $linked['FilePath']='Anlagen/link.pdf'
        [void][IO.File]::CreateSymbolicLink((Join-Path $work $linked.FilePath),(Join-Path $work $regular[0].FilePath))
        $linkCase = New-AttachmentVariant xr_link -Documents @($linked)
        Invoke-Cli 3 @($linkCase,$badTarget) | Out-Null
        Assert-Test ((Get-BytesSha256 ([IO.File]::ReadAllBytes($badTarget))) -ceq $targetHash) 'Symlink attachment changed target'
    }
    # Mock must understand the new contract without emitting real payload data.
    $previousAttachmentMock = [Environment]::GetEnvironmentVariable('DLPXRECHNUNG_ALLOW_MOCK','Process')
    try {
        $env:DLPXRECHNUNG_ALLOW_MOCK = '1'
        $mockAttachmentOut = Join-Path $work 'mock-attachments.xml'
        Invoke-Cli 0 @($sanSource,$mockAttachmentOut,'--mock') | Out-Null
        $mockAttachmentDoc = Read-TestXml $mockAttachmentOut
        Assert-Test ($mockAttachmentDoc.DocumentElement.Name -ceq 'DlpXRechnungMock' -and $mockAttachmentDoc.DocumentElement.ChildNodes.Count -eq 0 -and @($mockAttachmentDoc.SelectNodes('//comment()')).Count -eq 0) 'Mock emitted attachment or comment payload'
        $mockAttachmentHash = Get-BytesSha256 ([IO.File]::ReadAllBytes($mockAttachmentOut))
        Invoke-Cli 3 @((New-AttachmentVariant xr_mock_invalid -Documents $xmlOnly),$mockAttachmentOut,'--mock','--mock-exitcode','5') | Out-Null
        Assert-Test ((Get-BytesSha256 ([IO.File]::ReadAllBytes($mockAttachmentOut))) -ceq $mockAttachmentHash) 'Invalid mock attachment changed output'
    } finally { [Environment]::SetEnvironmentVariable('DLPXRECHNUNG_ALLOW_MOCK',$previousAttachmentMock,'Process') }
    $negative = [ordered]@{
        peppol = @{'ExportSettings/ValidationRules'='PEPPOL'}
        unsupported = @{'ExportSettings/Version'='2.6'}
        badtotal = @{'Totals/GrossAmount'='108'}
        discount = @{'Payment/SkontoMat'='1'}
        'no-reference' = @{'Head/DocumentType'='384'}
        'self-reference' = @{'Head/DocumentType'='384';'Head/OriginalInvoiceNo'='TEST-2026-001'}
        'orphan-reference-date' = @{'Head/OriginalInvoiceDate'='2026-12-01'}
        'bad-reference-date' = @{'Head/OriginalInvoiceNo'='TEST-2026-000';'Head/OriginalInvoiceDate'='2026-13-01'}
        'unknown-payment' = @{'Payment/PaymentMeansCode'='49'}
        'empty-payment' = @{'Payment/PaymentMeansCode'=''}
        'cash-with-account' = @{'Payment/PaymentMeansCode'='10'}
        'bad-iban' = @{'Payment/BankAccounts/BankAccount/AccountID'='DE001234'}
        'bad-bic' = @{'Payment/BankAccounts/BankAccount/BIC'='INVALID'}
        'bad-country' = @{'Seller/Country'='ZZ'}
        'bad-currency' = @{'Head/Currency'='XYZ'}
        'missing-endpoint' = @{'ExportSettings/Format'='XRECHNUNG';'ExportSettings/Profile'='AUTO';'Buyer/ElectronicAddress'='';'Buyer/ElectronicAddressSchemeID'=''}
        'missing-endpoint-scheme' = @{'Seller/ElectronicAddressSchemeID'=''}
        'bad-endpoint-scheme' = @{'Buyer/ElectronicAddressSchemeID'='9999'}
        'bad-endpoint-value' = @{'Buyer/ElectronicAddress'='one@example.invalid;two@example.invalid'}
        'contact-not-endpoint' = @{'ExportSettings/Format'='XRECHNUNG';'ExportSettings/Profile'='AUTO';'Seller/ContactEMail'=''}
        'missing-contact-name' = @{'ExportSettings/Format'='XRECHNUNG';'ExportSettings/Profile'='AUTO';'Seller/ContactName'=''}
        'missing-contact-phone' = @{'ExportSettings/Format'='XRECHNUNG';'ExportSettings/Profile'='AUTO';'Seller/ContactPhone'=''}
        'orphan-register-scheme' = @{'Seller/LegalRegistrationSchemeID'='0088'}
        'bad-register-scheme' = @{'Seller/LegalRegistrationID'='TEST';'Seller/LegalRegistrationSchemeID'='9999'}
        'missing-account-id' = @{'Payment/BankAccounts/BankAccount/AccountID'=''}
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
    # Structural errors and invalid comment text, with the same atomic target protection.
    foreach ($kind in @('old-version','duplicate-seller','duplicate-endpoint','duplicate-bank-group','duplicate-account-id','empty-identifier','duplicate-identifier-scheme','missing-accounts30','missing-accounts58','legacy-seller-iban','bad-comment-double-hyphen','bad-comment-ending-hyphen','bad-comment-markup')) {
        $file = New-Variant "v2_bad_$kind"
        $doc = Read-TestXml $file
        $root = $doc.DocumentElement
        $seller = $root.SelectSingleNode('Seller'); $payment = $root.SelectSingleNode('Payment')
        switch ($kind) {
            'old-version' { $root.SetAttribute('version','1.0') }
            'duplicate-seller' { [void]$root.AppendChild($seller.CloneNode($true)) }
            'duplicate-endpoint' { [void]$seller.AppendChild($seller.SelectSingleNode('ElectronicAddress').CloneNode($true)) }
            'duplicate-bank-group' { [void]$payment.AppendChild($payment.SelectSingleNode('BankAccounts').CloneNode($true)) }
            'duplicate-account-id' { $account=$payment.SelectSingleNode('BankAccounts/BankAccount'); [void]$account.AppendChild($account.SelectSingleNode('AccountID').CloneNode($true)) }
            'empty-identifier' { $group=$doc.CreateElement('Identifiers'); $group.InnerXml='<Identifier><SchemeID>0088</SchemeID></Identifier>'; [void]$seller.AppendChild($group) }
            'duplicate-identifier-scheme' { $group=$doc.CreateElement('Identifiers'); $group.InnerXml='<Identifier><ID>123</ID><SchemeID>0088</SchemeID><SchemeID>0060</SchemeID></Identifier>'; [void]$seller.AppendChild($group) }
            'missing-accounts30' { $payment.SelectSingleNode('PaymentMeansCode').InnerText='30'; [void]$payment.RemoveChild($payment.SelectSingleNode('BankAccounts')) }
            'missing-accounts58' { [void]$payment.RemoveChild($payment.SelectSingleNode('BankAccounts')) }
            'legacy-seller-iban' { $legacy=$doc.CreateElement('IBAN'); $legacy.InnerText='DE89370400440532013000'; [void]$seller.AppendChild($legacy) }
            default {
                $group=$doc.CreateElement('InvoiceComments'); $comment=$doc.CreateElement('Comment')
                if ($kind -eq 'bad-comment-double-hyphen') { $comment.InnerText='A--B' }
                elseif ($kind -eq 'bad-comment-ending-hyphen') { $comment.InnerText='A-' }
                else { $comment.InnerXml='<private>data</private>' }
                [void]$group.AppendChild($comment); [void]$root.SelectSingleNode('Meta').AppendChild($group)
            }
        }
        $doc.Save($file)
        $before=Get-BytesSha256 ([IO.File]::ReadAllBytes($sample))
        Invoke-Cli 3 @($file,$sample) | Out-Null
        Assert-Test ((Get-BytesSha256 ([IO.File]::ReadAllBytes($sample))) -ceq $before) "$kind overwrote target"
        if ($kind -eq 'old-version') {
            $previousMock=[Environment]::GetEnvironmentVariable('DLPXRECHNUNG_ALLOW_MOCK','Process')
            try {
                [Environment]::SetEnvironmentVariable('DLPXRECHNUNG_ALLOW_MOCK','1','Process')
                Invoke-Cli 3 @($file,$sample,'--mock') | Out-Null
                Assert-Test ((Get-BytesSha256 ([IO.File]::ReadAllBytes($sample))) -ceq $before) 'Mock accepted legacy transfer'
            } finally { [Environment]::SetEnvironmentVariable('DLPXRECHNUNG_ALLOW_MOCK',$previousMock,'Process') }
        }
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
    Assert-Test ($manifest.Count -eq 39 -and @($manifest | Where-Object { $_.Contains('expectedRule') }).Count -eq 2) 'Incomplete test manifest'
    [IO.File]::WriteAllText($manifestPath, (ConvertTo-Json -InputObject ($manifest.ToArray()) -Depth 4), $utf8)
    Write-Host "$Framework : 37 positive invoices, 2 KoSIT negative inputs and CLI tests passed (validator run separate)"
} finally { Remove-Item -LiteralPath $work -Recurse -Force }
