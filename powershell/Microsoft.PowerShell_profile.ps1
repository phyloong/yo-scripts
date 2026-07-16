# Microsoft.PowerShell_profile.ps1 - yo-scripts entry point.
#
# Enable on any machine by adding this ONE line to your $PROFILE
# (run `echo $PROFILE` to see its path; create the file if it does not exist):
#
#     . "C:\path\to\yo-scripts\powershell\Microsoft.PowerShell_profile.ps1"
#
# Core scripts load relative to this file via $PSScriptRoot (the repo), so the repo
# can live anywhere. Machine-local extras (.completions / .profiles) load from next
# to $PROFILE. You never need to copy the repo's scripts into $PROFILE's directory.

# --- Optional modules (uncomment after installing, e.g. `Install-Module posh-git`) ---
# PowerShellGet\Install-Module posh-git -Scope AllUsers -Force
# Import-Module posh-git
# Import-Module DockerCompletion

# --- PSReadLine: edit mode, colors, key bindings ---
$PSReadLineOptions = @{
    BellStyle                     = "Visual"
    EditMode                      = "Emacs"
    HistoryNoDuplicates           = $true
    HistorySearchCursorMovesToEnd = $true
    Colors                        = @{
        Command            = 'Magenta'
        Number             = 'DarkYellow'
        Member             = '#FFD700'  # Gold
        Operator           = '#4682B4'  # SteelBlue
        Type               = '#8A2BE2'  # BlueViolet
        Variable           = 'DarkGreen'
        Parameter          = 'DarkCyan'
        ContinuationPrompt = '#C6E2FF'  # LightSteelBlue-ish
        Default            = 'DarkCyan'

        Emphasis           = '#FF7F00'  # DarkOrange
        Error              = '#FF0000'  # Red
        Selection          = '#27408B'  # RoyalBlue
        Comment            = '#F0FFF0'  # Honeydew
        Keyword            = '#FF6EB4'  # HotPink
        String             = '#008B45'  # SpringGreen
    }
}

Set-PSReadLineOption @PSReadLineOptions

Set-PSReadLineKeyHandler -Chord Ctrl+LeftArrow -Function BackwardWord
Set-PSReadLineKeyHandler -Chord Ctrl+RightArrow -Function ForwardWord
Set-PSReadLineKeyHandler -Chord Ctrl+Backspace -Function BackwardKillWord
Set-PSReadLineKeyHandler -Chord Alt+Backspace -Function KillWord
Set-PSReadLineKeyHandler -Chord Ctrl+Delete -Function BackwardKillWord
Set-PSReadLineKeyHandler -Chord Alt+Delete -Function KillWord

# --- Core scripts (env vars, aliases, functions) from the repo's core/ subfolder ---
# Loop over every *.ps1 there (no hardcoded names). `foreach` (not ForEach-Object) so
# dot-sourced definitions persist in the session scope. Sorted by name for deterministic order.
$coreDir = Join-Path $PSScriptRoot 'core'
if (Test-Path $coreDir) {
    foreach ($f in Get-ChildItem -Path (Join-Path $coreDir '*') -Include *.ps1 -File | Sort-Object Name) {
        Write-Host -ForegroundColor Green "Loading core: $($f.Name)"
        . $f.FullName
    }
} else {
    Write-Host -ForegroundColor Yellow "yo-scripts: core directory not found: $coreDir"
}

# --- Machine-local extras: .completions / .profiles live next to $PROFILE (not in the repo) ---
if ($PROFILE) {
    $profileDir = Split-Path -Parent $PROFILE
    $PwshDirs = @{ completion = '.completions'; script = '.profiles' }
    foreach ($kv in $PwshDirs.GetEnumerator()) {
        $tmpDir = Join-Path -Path $profileDir -ChildPath $kv.Value
        if (Test-Path $tmpDir) {
            foreach ($f in Get-ChildItem -Path (Join-Path $tmpDir '*') -Include *.ps1 -File) {
                Write-Host -ForegroundColor Green "Loading $($kv.Key): $($f.Name)"
                . $f.FullName
            }
        }
    }
}
