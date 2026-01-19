# The file can be shown in command `echo $PROFILE`.

# PowerShellGet\Install-Module posh-git -Scope AllUsers -Force
# Import-Module posh-git

# Import-Module DockerCompletion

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
        ContinuationPrompt = '#C6E2FF'  # SlateGray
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

$PwshDirs = @{
    completion = ".completions";
    script = ".profiles"
}
foreach ($kv in $PwshDirs.GetEnumerator()) {
    $tmpDir = Join-Path -Path $PSScriptRoot -ChildPath $($kv.Value)
    if (Test-Path $tmpDir) {
        Get-ChildItem -Path $tmpDir/* -Include *.ps1,*.bat -File | ForEach-Object {
            Write-Host -ForegroundColor Green "Loading $($kv.Key): $($_.Name)"
            . $_.FullName
        }
    }
}
