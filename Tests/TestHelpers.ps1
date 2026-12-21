#requires -Version 7.0
# Shared test helpers; no external PowerShell modules.
function Assert-Test {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw $Message }
}

function Read-TestXml {
    param([string]$Path)
    $settings = [System.Xml.XmlReaderSettings]::new()
    $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
    $settings.XmlResolver = $null
    $reader = [System.Xml.XmlReader]::Create($Path, $settings)
    try {
        $document = [System.Xml.XmlDocument]::new()
        $document.PreserveWhitespace = $true
        $document.XmlResolver = $null
        $document.Load($reader)
        return ,$document
    } finally { $reader.Dispose() }
}

function Read-StrictUtf8 {
    param([byte[]]$Bytes)
    $text = [System.Text.UTF8Encoding]::new($false, $true).GetString($Bytes)
    if ($text.StartsWith([string][char]0xFEFF, [StringComparison]::Ordinal)) {
        $text = $text.Substring(1)
    }
    return $text
}

function Test-Utf8Bom {
    param([byte[]]$Bytes)
    return ($Bytes.Length -ge 3 -and $Bytes[0] -eq 0xEF -and $Bytes[1] -eq 0xBB -and $Bytes[2] -eq 0xBF)
}

function Invoke-TestProcess {
    param([string]$Executable, [string[]]$Arguments, [string]$WorkingDirectory, [int]$Expected)
    $start = [System.Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $Executable
    $start.WorkingDirectory = $WorkingDirectory
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    # Capture raw bytes: no console/codepage conversions by PowerShell.
    foreach ($argument in $Arguments) { $start.ArgumentList.Add($argument) }
    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $start
    $stdout = [IO.MemoryStream]::new()
    $stderr = [IO.MemoryStream]::new()
    try {
        if (-not $process.Start()) { throw "Could not start $Executable" }
        $outTask = $process.StandardOutput.BaseStream.CopyToAsync($stdout)
        $errTask = $process.StandardError.BaseStream.CopyToAsync($stderr)
        if (-not $process.WaitForExit(60000)) {
            $process.Kill($true)
            $process.WaitForExit()
            throw "CLI timed out: $($Arguments -join ' ')"
        }
        [void]($outTask.GetAwaiter().GetResult())
        [void]($errTask.GetAwaiter().GetResult())
        $outText = Read-StrictUtf8 -Bytes $stdout.ToArray()
        $errText = Read-StrictUtf8 -Bytes $stderr.ToArray()
        Assert-Test ($process.ExitCode -eq $Expected) "CLI [$($Arguments -join ' ')]: expected exit $Expected, got $($process.ExitCode).`nstdout: $outText`nstderr: $errText"
        return [pscustomobject]@{ StdOut = $outText; StdErr = $errText }
    } finally {
        $process.Dispose()
        $stdout.Dispose()
        $stderr.Dispose()
    }
}
