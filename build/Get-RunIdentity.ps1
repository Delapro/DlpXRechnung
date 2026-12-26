#requires -Version 7.0
[CmdletBinding()]
param([switch]$Markdown)

# Read the repository HEAD, not the vendored Computerhof repository or an
# assumed branch tip. A missing checkout must not be reported as verified.
$root = Split-Path $PSScriptRoot -Parent
$checkout = $null
if ((Test-Path -LiteralPath (Join-Path $root '.git')) -and (Get-Command git -ErrorAction SilentlyContinue)) {
    try {
        $head = & git -C $root rev-parse --verify HEAD 2>$null
        if ($LASTEXITCODE -eq 0 -and [string]$head -match '^[0-9a-f]{40}$') { $checkout = [string]$head }
    } catch { $checkout = $null }
}
$inActions = $env:GITHUB_ACTIONS -eq 'true'
$identity = [pscustomobject][ordered]@{
    Repository = if ($inActions) { $env:GITHUB_REPOSITORY } else { $null }
    EventCommit = if ($inActions) { $env:GITHUB_SHA } else { $null }
    CheckoutCommit = $checkout
    WorkflowCommit = if ($inActions) { $env:GITHUB_WORKFLOW_SHA } else { $null }
    RunId = if ($inActions) { $env:GITHUB_RUN_ID } else { $null }
    RunAttempt = if ($inActions) { $env:GITHUB_RUN_ATTEMPT } else { $null }
    Event = if ($inActions) { $env:GITHUB_EVENT_NAME } else { $null }
    RunUrl = if ($inActions) { "$env:GITHUB_SERVER_URL/$env:GITHUB_REPOSITORY/actions/runs/$env:GITHUB_RUN_ID" } else { $null }
}
if (-not $Markdown) { $identity; return }
$headText = if ($identity.CheckoutCommit) { "``$($identity.CheckoutCommit)``" } else { 'nicht ermittelt' }
"**Checkout-Commit (Git HEAD):** $headText"
''
if ($inActions) {
    "**GitHub-Ereignis-Commit:** ``$($identity.EventCommit)``"
    ''
    "**Workflow-Lauf:** [$($identity.Repository) / $($identity.RunId)]($($identity.RunUrl)), Versuch $($identity.RunAttempt), Ereignis $($identity.Event)"
    ''
    if ($identity.CheckoutCommit -and $identity.CheckoutCommit -ne $identity.EventCommit) {
        '**Hinweis:** Checkout-Commit und Ereignis-Commit unterscheiden sich.'
        ''
    }
} else {
    'Lokale Vorschau – kein GitHub-Actions-Lauf.'
    ''
}
