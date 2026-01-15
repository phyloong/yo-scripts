function X.SleepTimeout {
    param (
        [Parameter(Mandatory = $true, ParameterSetName = 'Hours')]
        [Parameter(Mandatory = $true, ParameterSetName = 'Minutes')]
        [Parameter(Mandatory = $true, ParameterSetName = 'Seconds')]
        [switch]$Set,
        [Parameter(Mandatory = $true, ParameterSetName = 'Hours')]
        [int]$Hours,
        [Parameter(Mandatory = $true, ParameterSetName = 'Minutes')]
        [int]$Minutes,
        [Parameter(Mandatory = $true, ParameterSetName = 'Seconds')]
        [int]$Seconds,
        [Parameter(Mandatory = $true, ParameterSetName = 'Show')]
        [switch]$Show
    )
    $output = powercfg /GETACTIVESCHEME
    if ($output -match '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}') {
        $guid = $Matches[0]
    } else {
        Write-Error ":( Failed to get active scheme GUID"
        return
    }
    switch ($PSCmdlet.ParameterSetName) {
        'Hours' { $timeout = $Hours * 60 * 60 }
        'Minutes' { $timeout = $Minutes * 60 }
        'Seconds' { $timeout = $Seconds }
        'Show' {
            powercfg /QUERY $guid SUB_SLEEP STANDBYIDLE
            return
        }
        Default {
            Write-Error ":( Please use -Set and specify -Hours, -Minutes, or -Seconds"
            return
        }
    }
    if ((Get-CimInstance -Class Win32_Battery).BatteryStatus -eq 1) {
        powercfg /SETDCVALUEINDEX $guid SUB_SLEEP STANDBYIDLE $timeout
        Write-Host ":) Set DC sleep timeout to $timeout seconds"
    } else {
        powercfg /SETACVALUEINDEX $guid SUB_SLEEP STANDBYIDLE $timeout
        Write-Host ":) Set AC sleep timeout to $timeout seconds"
    }
}

function X.CreateFolderAndShortcut {
    param (
        [Parameter(Mandatory = $true)]
        [string]$Path
    )
    if (!(Test-Path $Path)) {
        New-Item -Path $Path -ItemType Directory
        Write-Host ":) Created folder: $Path"
    } else {
        Write-Host ":( Folder already exists: $Path"
    }
    $desktopPath = [Environment]::GetFolderPath("Desktop")
    $shortcutPath = Join-Path $desktopPath "$(Split-Path $Path -Leaf).lnk"
    if (!(Test-Path $shortcutPath)) {
        $WScriptShell = New-Object -ComObject WScript.Shell
        $shortcut = $WScriptShell.CreateShortcut($shortcutPath)
        $shortcut.TargetPath = $Path
        $shortcut.Save()
        Write-Host ":) Created shortcut: $shortcutPath"
    } else {
        Write-Host ":( Shortcut already exists: $shortcutPath"
    }
}

function X.GetTarget {
    param (
        [Parameter(Mandatory = $true)]
        [string]$Path
    )
    $WScriptShell = New-Object -ComObject WScript.Shell
    $shortcut = $WScriptShell.CreateShortcut($Path)
    Write-Host $shortcut.TargetPath
}