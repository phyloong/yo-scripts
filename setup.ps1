#Requires -Version 5.1
<#
.SYNOPSIS
    One-click setup for yo-scripts.

.DESCRIPTION
    Wires the current host's $PROFILE to dot-source the yo-scripts entry point
    (powershell\DOLLAR_PROFILE.ps1), so core scripts, aliases and
    functions load on every shell start.

    Idempotent - safe to run repeatedly. The repo can live anywhere; the added
    line points at the entry point next to this script.

    Targets whichever host runs it: the PowerShell 7 profile under pwsh, or the
    5.1 profile under powershell.exe. Override with -ProfilePath.

.PARAMETER ProfilePath
    Profile file to modify. Defaults to the current session's $PROFILE.

.EXAMPLE
    pwsh -File .\setup.ps1
.EXAMPLE
    powershell -File .\setup.ps1
#>
[CmdletBinding()]
param(
    [string]$ProfilePath
)

$ErrorActionPreference = 'Stop'

# --- Locate the entry point relative to this script (the repo root) ---
if (-not $PSScriptRoot) {
    Write-Host -ForegroundColor Red ":( Could not determine script location. Run via 'pwsh -File .\setup.ps1'."
    exit 1
}
$entryPath = Join-Path $PSScriptRoot 'powershell\DOLLAR_PROFILE.ps1'
if (-not (Test-Path $entryPath)) {
    Write-Host -ForegroundColor Red ":( Entry point not found: $entryPath"
    exit 1
}
$entryPath = (Resolve-Path $entryPath).Path

# --- Resolve the target profile (defaults to the current host's $PROFILE) ---
$profileFile = if ($ProfilePath) { $ProfilePath } else { $PROFILE }
if (-not $profileFile) {
    Write-Host -ForegroundColor Red ":( Could not determine `$PROFILE. Pass -ProfilePath explicitly."
    exit 1
}

$edition = $PSVersionTable.PSEdition   # Core (pwsh 7) or Desktop (5.1)
$psver   = $PSVersionTable.PSVersion.ToString()
Write-Host -ForegroundColor Cyan "Host:    PowerShell $psver ($edition edition)"
Write-Host -ForegroundColor Cyan "Profile: $profileFile"
Write-Host -ForegroundColor Cyan "Entry:   $entryPath"
Write-Host ''

# --- Ensure the profile file (and its parent directory) exist ---
if (-not (Test-Path $profileFile)) {
    try {
        New-Item -Path $profileFile -ItemType File -Force | Out-Null
        Write-Host -ForegroundColor Green ":) Created profile file: $profileFile"
    } catch {
        Write-Host -ForegroundColor Red ":( Failed to create profile file: $($_.Exception.Message)"
        exit 1
    }
}

# --- Idempotency: skip only if the entry point is already dot-sourced from the profile ---
# Check for an actual dot-source line (". "<path>") rather than a bare substring match,
# so a mention in a comment or an unrelated line does not count as configured.
$existing = Get-Content -Raw $profileFile
if ($null -eq $existing) { $existing = '' }
# Normalize separators so a line written with '/' still matches one written with '\'.
$needle = $entryPath -replace '/', '\'
$hay    = $existing  -replace '/', '\'
# Accept both quoted (. "path") and bare (. C:\...\x.ps1) dot-source lines, optionally
# followed by a trailing comment. Lines that merely mention the path do not count.
$lineRe = '^\s*\.\s*["'']?' + [regex]::Escape($needle) + '["'']?\s*(#.*)?$'
$already = @($hay -split "`r?`n" | Where-Object { $_ -match $lineRe })
if ($already.Count -gt 0) {
    Write-Host -ForegroundColor Yellow ":) Already configured - the entry point is already referenced in your profile."
    Write-Host -ForegroundColor Yellow "    If you moved the repo, remove the old line first, then re-run."
    return
}

# --- Append the dot-source line ---
# Append mode preserves the existing file's bytes/encoding; the added block is ASCII, so it
# is byte-identical across encodings (safe under PS 5.1 on Chinese Windows as well as PS 7).
$line   = ". `"$entryPath`""
$header = "# --- yo-scripts (added by setup.ps1) ---"
$block  = "$header`r`n$line"
if ($existing -ne '' -and -not $existing.EndsWith("`n")) {
    $block = "`r`n" + $block     # separate from a last line that has no trailing newline
}

try {
    Add-Content -Path $profileFile -Value $block
} catch {
    Write-Host -ForegroundColor Red ":( Failed to write to profile: $($_.Exception.Message)"
    exit 1
}

Write-Host -ForegroundColor Green ":) Added to $profileFile :"
Write-Host -ForegroundColor Green "    $header"
Write-Host -ForegroundColor Green "    $line"
Write-Host ''
Write-Host -ForegroundColor Cyan "Reload to apply:  . `$PROFILE   (or restart your shell)"
Write-Host -ForegroundColor Cyan "Machine-local extras (.completions / .profiles) go next to `$PROFILE."
Write-Host -ForegroundColor Cyan "Optional modules (posh-git, etc.) are commented near the top of the entry point."
