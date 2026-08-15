# DOLLAR_PROFILE.ps1 - yo-scripts entry point.
#
# Enable on any machine by adding this ONE line to your $PROFILE
# (run `echo $PROFILE` to see its path; create the file if it does not exist):
#
#     . "<repo-path>\powershell\DOLLAR_PROFILE.ps1"
#
# Core scripts load relative to this file via $PSScriptRoot (the repo), so the repo
# can live anywhere. Machine-local extras (.completions / .profiles) load from next
# to $PROFILE; under PS 7 they also load from the sibling WindowsPowerShell
# directory (PS 5.1's home), so both shells share one extras directory. You never
# need to copy the repo's scripts into $PROFILE's directory.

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

# --- Project root for project-aware helpers (e.g. X.SelfUpdate reads this) ---
# $PSScriptRoot is the directory of this entry point (<repo>/powershell), so the
# repo root is one level up. Set as an env var so functions can find the repo
# without having to walk the filesystem.
$env:YO_SCRIPTS_HOME = Split-Path -Parent $PSScriptRoot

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
# PS 7's $PROFILE lives in Documents\PowerShell while 5.1's lives in
# Documents\WindowsPowerShell. Under PS 7, also load the WindowsPowerShell
# directory's extras so one shared directory (WindowsPowerShell) serves both
# shells; keep machine-local fragments in a single place.
#
# Extras echo their full path (two candidate dirs now), but with a leading
# home-directory prefix swapped for "~" to keep the line compact.
$shortenPath = {
    param($Path)
    $prefix = @("$env:USERPROFILE", "$HOME") | Where-Object { $_ } |
        Sort-Object Length -Descending | Select-Object -First 1
    if ($prefix -and $Path.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
        return '~' + $Path.Substring($prefix.Length)
    }
    return $Path
}
if ($PROFILE) {
    $profileDir = Split-Path -Parent $PROFILE
    $extraDirs = @($profileDir)
    if ($PSVersionTable.PSVersion.Major -ge 6) {
        $sharedDir = Join-Path (Split-Path -Parent $profileDir) 'WindowsPowerShell'
        if ((Test-Path $sharedDir) -and ($sharedDir -ne $profileDir)) { $extraDirs += $sharedDir }
    }
    foreach ($extraDir in $extraDirs) {
        foreach ($dirName in @('.completions', '.profiles')) {
            $tmpDir = Join-Path -Path $extraDir -ChildPath $dirName
            if (Test-Path $tmpDir) {
                foreach ($f in Get-ChildItem -Path (Join-Path $tmpDir '*') -Include *.ps1 -File) {
                    Write-Host -ForegroundColor Green "Loading $(& $shortenPath $f.FullName)"
                    . $f.FullName
                }
            }
        }
    }
}
