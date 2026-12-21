#requires -Version 7.0
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Left, [Parameter(Mandatory)][string]$Right)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/TestHelpers.ps1"

function Get-XmlContent {
    param([Xml.XmlElement]$Element)
    # Match the previous comparator: ignore comments/PIs and formatting whitespace
    # between elements, but preserve leaf text and non-whitespace mixed content.
    $hasElements = $null -ne $Element.SelectSingleNode('*')
    $text = [Text.StringBuilder]::new()
    foreach ($node in $Element.ChildNodes) {
        if ($node -is [Xml.XmlElement]) {
            if ($text.Length -gt 0 -and (-not $hasElements -or -not [string]::IsNullOrWhiteSpace($text.ToString()))) { $text.ToString() }
            [void]$text.Clear()
            ,$node
        } elseif ($node.NodeType -in @('Text','CDATA','Whitespace','SignificantWhitespace')) {
            [void]$text.Append($node.Value)
        }
    }
    if ($text.Length -gt 0 -and (-not $hasElements -or -not [string]::IsNullOrWhiteSpace($text.ToString()))) { $text.ToString() }
}

function Compare-XmlElement {
    param([Xml.XmlElement]$A, [Xml.XmlElement]$B, [string]$Context)
    Assert-Test ([string]::Equals($A.LocalName,$B.LocalName,[StringComparison]::Ordinal) -and [string]::Equals($A.NamespaceURI,$B.NamespaceURI,[StringComparison]::Ordinal)) "XML differs: $Context (element name/namespace)"
    $path = "$Context/$($A.LocalName)"
    $attrsA = @($A.Attributes | Where-Object { $_.NamespaceURI -cne 'http://www.w3.org/2000/xmlns/' })
    $attrsB = @($B.Attributes | Where-Object { $_.NamespaceURI -cne 'http://www.w3.org/2000/xmlns/' })
    Assert-Test ($attrsA.Count -eq $attrsB.Count) "XML differs: $path (attribute count)"
    foreach ($attr in $attrsA) {
        $other = $B.GetAttributeNode($attr.LocalName,$attr.NamespaceURI)
        Assert-Test ($null -ne $other -and [string]::Equals($attr.Value,$other.Value,[StringComparison]::Ordinal)) "XML differs: $path (attribute $($attr.LocalName))"
    }
    $contentA = @(Get-XmlContent $A)
    $contentB = @(Get-XmlContent $B)
    Assert-Test ($contentA.Count -eq $contentB.Count) "XML differs: $path (content count)"
    for ($i = 0; $i -lt $contentA.Count; $i++) {
        if ($contentA[$i] -is [Xml.XmlElement] -and $contentB[$i] -is [Xml.XmlElement]) {
            Compare-XmlElement $contentA[$i] $contentB[$i] "$path[$i]"
        } else {
            Assert-Test ($contentA[$i] -is [string] -and $contentB[$i] -is [string] -and [string]::Equals($contentA[$i],$contentB[$i],[StringComparison]::Ordinal)) "XML differs: $path[$i] (text/order)"
        }
    }
}

$Left = (Resolve-Path -LiteralPath $Left).Path
$Right = (Resolve-Path -LiteralPath $Right).Path
$casesA = @(Read-StrictUtf8 ([IO.File]::ReadAllBytes((Join-Path $Left 'manifest.json'))) | ConvertFrom-Json -AsHashtable)
$casesB = @(Read-StrictUtf8 ([IO.File]::ReadAllBytes((Join-Path $Right 'manifest.json'))) | ConvertFrom-Json -AsHashtable)
Assert-Test ($casesA.Count -gt 0 -and $casesA.Count -eq $casesB.Count) 'Fixture manifests differ or are empty'
for ($i = 0; $i -lt $casesA.Count; $i++) {
    $a = $casesA[$i]
    $b = $casesB[$i]
    Assert-Test ($a.Count -eq $b.Count) 'Fixture manifests differ (field count)'
    foreach ($key in $a.Keys) {
        Assert-Test ($b.Contains($key) -and [string]::Equals([string]$a[$key],[string]$b[$key],[StringComparison]::Ordinal)) "Fixture manifests differ (case $i, $key)"
    }
    $name = $a.file
    Assert-Test ($name -cmatch '^[a-zA-Z0-9_]+\.xml$') 'Unexpected filename in manifest'
    $docA = Read-TestXml (Join-Path $Left $name)
    $docB = Read-TestXml (Join-Path $Right $name)
    Compare-XmlElement $docA.DocumentElement $docB.DocumentElement $name
}
Write-Host "$($casesA.Count) XML documents match across platforms"
