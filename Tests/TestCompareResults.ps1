#requires -Version 7.0
# Small regression test for the XML comparison itself, without building the CLI.
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/TestHelpers.ps1"
$temp = Join-Path ([IO.Path]::GetTempPath()) ('dlp-compare-' + [guid]::NewGuid().ToString('N'))
$left = Join-Path $temp 'left'
$right = Join-Path $temp 'right'
$encoding = [Text.UTF8Encoding]::new($false)
try {
    [IO.Directory]::CreateDirectory($left) | Out-Null
    [IO.Directory]::CreateDirectory($right) | Out-Null
    $manifest = '[{"file":"sample.xml","validator":"mustang","profile":"EN16931"}]'
    foreach ($dir in @($left,$right)) { [IO.File]::WriteAllText((Join-Path $dir 'manifest.json'),$manifest,$encoding) }
    $a = '<a:Root xmlns:a="urn:a" xmlns:b="urn:b" b:code="1" id="2"><a:Line>Prüfung</a:Line><a:Terms>10 Tage&#10;2 %</a:Terms></a:Root>'
    $b = @'
<x:Root xmlns:y="urn:b" xmlns:x="urn:a" id="2" y:code="1">
  <x:Line>Prüfung</x:Line>
  <x:Terms>10 Tage&#10;2 %</x:Terms>
</x:Root>
'@
    [IO.File]::WriteAllText((Join-Path $left 'sample.xml'),$a,$encoding)
    [IO.File]::WriteAllText((Join-Path $right 'sample.xml'),$b,$encoding)
    & "$PSScriptRoot/CompareResults.ps1" -Left $left -Right $right
    $different = @(
        $b.Replace('Prüfung','prüfung'),
        $b.Replace('urn:b','urn:other'),
        $b.Replace('y:code="1"','y:code="2"'),
        $b.Replace('10 Tage&#10;2 %','10 Tage 2 %'),
        $b.Replace('<x:Line>Prüfung</x:Line>','<x:Other>Prüfung</x:Other>')
    )
    foreach ($xml in $different) {
        [IO.File]::WriteAllText((Join-Path $right 'sample.xml'),$xml,$encoding)
        $failed = $false
        try { & "$PSScriptRoot/CompareResults.ps1" -Left $left -Right $right }
        catch {
            if ($_.Exception.Message -notlike 'XML differs:*') { throw }
            $failed = $true
        }
        Assert-Test $failed 'XML comparator accepted a changed document'
    }
    [IO.File]::WriteAllText((Join-Path $right 'sample.xml'),$b,$encoding)
    [IO.File]::WriteAllText((Join-Path $right 'manifest.json'),$manifest.Replace('mustang','kosit'),$encoding)
    $failed = $false
    try { & "$PSScriptRoot/CompareResults.ps1" -Left $left -Right $right }
    catch {
        if ($_.Exception.Message -notlike 'Fixture manifests differ*') { throw }
        $failed = $true
    }
    Assert-Test $failed 'XML comparator accepted a changed manifest'
    Write-Host 'XML comparator regression tests passed'
} finally { Remove-Item -LiteralPath $temp -Recurse -Force }
