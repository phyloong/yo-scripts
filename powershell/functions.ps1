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

function X._InvokeWinget_ {
    param (
        [string]$Subcommand,
        [string[]]$ArgsArray
    )

    # 1. Try normal execution
    winget $Subcommand @ArgsArray
    $exitCode = $LASTEXITCODE

    # 2. If failed and not an admin, try elevation
    if ($exitCode -ne 0) {
        $currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
        if (-not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
            # Only elevate if the error is related to permissions:
            # 0x80070005: Access Denied
            # 0x800702e4: The requested operation requires elevation
            if (@(0x80070005, 0x800702e4) -contains ($exitCode -band 0xFFFFFFFF)) {
                Write-Host ">>> Operation failed due to insufficient permissions, attempting to elevate..." -ForegroundColor Cyan

                # Prefer sudo (Windows 11)
                if (Get-Command sudo -ErrorAction SilentlyContinue) {
                    sudo winget $Subcommand @ArgsArray
                } else {
                    # Fallback to traditional new window elevation
                    $argString = "$Subcommand " + ($ArgsArray | ForEach-Object { if ($_ -match ' ') { "`"$_`"" } else { $_ } } | Out-String).Trim()
                    Start-Process powershell.exe -ArgumentList "-NoProfile", "-Command", "winget $argString; pause" -Verb RunAs -Wait
                }
            }
        }
    }
}

<#
.SYNOPSIS
    Accept a list of app IDs to update them via winget.

.PARAMETER Apps
    A list of app IDs.
#>
function X.WinUp {
    param (
        [array]$Apps
    )

    if ($Apps.Length -eq 0) {
        X._InvokeWinget_ "upgrade" @()
        return
    }

    foreach ($app in $Apps) {
        Write-Host -ForegroundColor Green ">>> Upgrading $app ..."
        if ($app.Contains(".")) {
            X._InvokeWinget_ "upgrade" @("--id", $app, "--accept-package-agreements", "--accept-source-agreements", "--architecture", "x64", "--silent")
        } else {
            X._InvokeWinget_ "upgrade" @($app, "--accept-package-agreements", "--accept-source-agreements", "--architecture", "x64", "--silent")
        }
    }
}

<#
.SYNOPSIS
    Accept a list of app IDs to install them via winget.

.PARAMETER Apps
    A list of app IDs.

.PARAMETER Location
    A base folder path. When specified, winget installs the app to Location\AppName using the -l option.
#>
function X.WinIn {
    param (
        [string[]]$Apps,
        [string]$Location = "C:\APPs"
    )

    if ($Apps.Count -eq 0) {
        Write-Host -ForegroundColor Red "Empty array. Exiting..."
        return
    }

    foreach ($app in $Apps) {
        $wingetArgs = @("--accept-package-agreements", "--accept-source-agreements", "--architecture", "x64", "--silent")
        if ($app.Contains(".")) {
            if ($Location -and !(Test-Path $Location)) {
                Write-Host -ForegroundColor Yellow "Warning: Location '$Location' does not exist, creating it..."
                New-Item -Path $Location -ItemType Directory -Force | Out-Null
            }
            $parts = $app.Split(".", 2)
            $dir = Join-Path $Location $parts[1]
            $dir = [System.IO.Path]::GetFullPath($dir)
            Write-Host -ForegroundColor Green ">>> Installing $app -> $dir ..."
            $wingetArgs += @("-l", "$dir", "--id", "$app")
        } else {
            Write-Host -ForegroundColor Green ">>> Installing $app (default location) ..."
            $wingetArgs += @("$app")
        }
        X._InvokeWinget_ "install" $wingetArgs
    }
}

<#
.SYNOPSIS
    Accept a list of app IDs to uninstall them via winget.

.PARAMETER Apps
    A list of app IDs.
#>
function X.WinRm {
    param (
        [array]$Apps
    )

    if ($Apps.Length -eq 0) {
        Write-Host -ForegroundColor Red "Empty array."
        return
    }

    foreach ($app in $Apps) {
        Write-Host -ForegroundColor Green ">>> Uninstalling $app ..."
        if ($app.Contains(".")) {
            X._InvokeWinget_ "uninstall" @("--id", $app)
        } else {
            X._InvokeWinget_ "uninstall" @($app)
        }
    }
}

<#
.SYNOPSIS
    Accept a pattern string and use it to find packages via winget.

.PARAMETER Apps
    A pattern string.
#>
function X.WinSe {
    param (
        [Parameter(Mandatory)]
        [string]$Ptn
    )

    winget search $Ptn --accept-package-agreements --accept-source-agreements
}

function X.SwitchIm {
    $main_key = "HKEY_CURRENT_USER\SOFTWARE\Microsoft\InputMethod\Settings\CHS"
    $key_name = "Enable Double Pinyin"
    REG QUERY $main_key /v $key_name | FINDSTR /i 0x1
    if ($?) {
        REG ADD $main_key /v $key_name /t REG_DWORD /d 0x0 /f
        Write-Host -ForegroundColor Green Switched to Full Pinyin
    } else {
        REG ADD $main_key /v $key_name /t REG_DWORD /d 0x1 /f
        Write-Host -ForegroundColor Green Switched to Double Pinyin
    }
}
