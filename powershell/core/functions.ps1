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

    winget $Subcommand @ArgsArray
    $exitCode = $LASTEXITCODE
    if ($exitCode -ne 0) {
        # Reconstruct the exact winget command line so the user can re-run it manually with elevation.
        # This is the raw `winget <subcommand> <args>` the function just executed (not the X.Win* wrapper).
        $parts = @('winget', $Subcommand)
        foreach ($a in $ArgsArray) {
            $parts += if ($a -match '\s') { "`"$a`"" } else { $a }
        }
        $cmdLine = $parts -join ' '
        if (Get-Command sudo -ErrorAction SilentlyContinue) {
            Write-Host -ForegroundColor Yellow ">>> winget failed with exit code $exitCode. To retry with elevation, run:"
            Write-Host -ForegroundColor Cyan "    sudo $cmdLine"
        } else {
            Write-Host -ForegroundColor Yellow ">>> winget failed with exit code $exitCode. To retry with elevation, run this in an elevated terminal:"
            Write-Host -ForegroundColor Cyan "    $cmdLine"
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
        [string[]]$Apps
    )

    if ($Apps.Count -eq 0) {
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
            if ($Location) {
                Write-Host -ForegroundColor Yellow "Warning: -Location is ignored for '$app' (no dotted ID). Installing to default location."
            }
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
        [string[]]$Apps
    )

    if ($Apps.Count -eq 0) {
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
    $main_key = "HKCU:\SOFTWARE\Microsoft\InputMethod\Settings\CHS"
    $key_name = "Enable Double Pinyin"
    $current = 0
    $item = Get-ItemProperty -Path $main_key -ErrorAction SilentlyContinue
    if ($null -ne $item -and $null -ne $item.$key_name) {
        $current = [int]$item.$key_name
    }
    if (-not (Test-Path $main_key)) {
        New-Item -Path $main_key -Force | Out-Null
    }
    if ($current -eq 1) {
        New-ItemProperty -Path $main_key -Name $key_name -Value 0 -PropertyType DWord -Force | Out-Null
        Write-Host -ForegroundColor Green "Switched to Full Pinyin"
    } else {
        New-ItemProperty -Path $main_key -Name $key_name -Value 1 -PropertyType DWord -Force | Out-Null
        Write-Host -ForegroundColor Green "Switched to Double Pinyin"
    }
}

<#
.SYNOPSIS
    Register the Xiaohe (小鹤) double pinyin scheme for Microsoft Pinyin if not already present.

.DESCRIPTION
    User-defined double pinyin schemes live under
    HKCU:\SOFTWARE\Microsoft\InputMethod\Settings\CHS as values named
    UserDefinedDoublePinyinScheme<N>, each formatted as: <Name>*<ver>*<sep>*<layout-data>.
    This function checks whether the Xiaohe layout is already registered by matching the
    scheme's layout content (the segment after the name) - NOT by name - so a Xiaohe scheme
    registered under any name is detected. If found, it reports the registered name.
    Otherwise it registers the layout as a new scheme named "XiaoHe".
#>
function X.RegisterXiaoHe {
    $key = "HKCU:\SOFTWARE\Microsoft\InputMethod\Settings\CHS"
    # Xiaohe double-pinyin layout (name-independent content; the segment after the scheme name).
    $xiaoheLayout = '2*^*iuvdjhcwfg^xmlnpbksqszxkrltvyovt'

    if (-not (Test-Path $key)) {
        New-Item -Path $key -Force | Out-Null
    }

    $item = Get-ItemProperty -Path $key -ErrorAction SilentlyContinue
    $indices = @()
    $existingName = $null
    if ($null -ne $item) {
        foreach ($prop in $item.PSObject.Properties) {
            if ($prop.Name -match '^UserDefinedDoublePinyinScheme(\d+)$') {
                $indices += [int]$Matches[1]
                if ($null -eq $existingName) {
                    $val = [string]$prop.Value
                    $star = $val.IndexOf('*')
                    $content = if ($star -ge 0) { $val.Substring($star + 1) } else { '' }
                    if ($content -eq $xiaoheLayout) {
                        $existingName = if ($star -ge 0) { $val.Substring(0, $star) } else { $val }
                    }
                }
            }
        }
    }

    if ($null -ne $existingName) {
        Write-Host -ForegroundColor Green "Xiaohe double pinyin is already registered (name: $existingName)."
        return
    }

    # Pick the first free index so scheme indices stay contiguous.
    $n = 0
    while ($indices -contains $n) { $n++ }
    $valueName = "UserDefinedDoublePinyinScheme$n"
    New-ItemProperty -Path $key -Name $valueName -Value ("XiaoHe*" + $xiaoheLayout) -PropertyType String -Force | Out-Null
    Write-Host -ForegroundColor Green "Registered Xiaohe double pinyin as '$valueName' (name: XiaoHe)."
}
