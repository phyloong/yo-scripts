function X.SleepTimeout {
    param (
        [Parameter(Mandatory = $true, ParameterSetName = 'Hours')]
        [Parameter(Mandatory = $true, ParameterSetName = 'Minutes')]
        [Parameter(Mandatory = $true, ParameterSetName = 'Seconds')]
        [switch]$Set,
        [Parameter(Mandatory = $true, ParameterSetName = 'Hours')]
        [ValidateRange(0, 315360000)]
        [int]$Hours,
        [Parameter(Mandatory = $true, ParameterSetName = 'Minutes')]
        [ValidateRange(0, 315360000)]
        [int]$Minutes,
        [Parameter(Mandatory = $true, ParameterSetName = 'Seconds')]
        [ValidateRange(0, 315360000)]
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
    }
    # Decide AC vs DC. Win32_Battery.BatteryStatus is documented as 1=Other, but in practice a
    # discharging battery reports 1 (plus 4=Low / 5=Critical); 3 (Full Charge) and 6-9
    # (Charging*) mean the machine is on AC. No battery (desktop) always means AC.
    $battery = Get-CimInstance -Class Win32_Battery -ErrorAction SilentlyContinue |
        Select-Object -First 1
    $onAc = $true
    if ($battery) {
        $status = [int]$battery.BatteryStatus
        $onAc = -not ($status -eq 1 -or $status -eq 4 -or $status -eq 5)
    }
    if (-not $onAc) {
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
    # Resolve to an absolute path so relative inputs produce working shortcuts.
    try {
        $fullPath = [System.IO.Path]::GetFullPath($Path)
    } catch {
        Write-Host ":( Invalid path: $Path" -ForegroundColor Red
        return
    }
    if (!(Test-Path -LiteralPath $fullPath)) {
        New-Item -Path $fullPath -ItemType Directory
        Write-Host ":) Created folder: $fullPath"
    } else {
        Write-Host ":( Folder already exists: $fullPath"
    }
    $desktopPath = [Environment]::GetFolderPath("Desktop")
    $leaf = Split-Path $fullPath -Leaf
    if (-not $leaf) {
        # Drive or UNC share root: Split-Path yields no leaf there (and -Qualifier can throw
        # on UNC under 5.1), so derive a sanitizable root name instead.
        $leaf = $fullPath.TrimEnd('\', '/')
    }
    $leaf = $leaf -replace '[\\/:]', ''
    if (-not $leaf) { $leaf = 'Folder' }
    $shortcutPath = Join-Path $desktopPath "$leaf.lnk"
    if (!(Test-Path $shortcutPath)) {
        $WScriptShell = New-Object -ComObject WScript.Shell
        $shortcut = $WScriptShell.CreateShortcut($shortcutPath)
        $shortcut.TargetPath = $fullPath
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
    if (-not (Test-Path -LiteralPath $Path)) {
        Write-Host ":( Shortcut not found: $Path" -ForegroundColor Yellow
        return
    }
    $WScriptShell = New-Object -ComObject WScript.Shell
    $shortcut = $WScriptShell.CreateShortcut($Path)
    Write-Host $shortcut.TargetPath
}

# Shared winget helper as a script-level ScriptBlock (not a function).
# Invisible to Get-Command and tab-completion, but reusable by all three X.Win* wrappers.
$script:_InvokeWinget_ = {
    param (
        [string]$Subcommand,
        [string[]]$ArgsArray
    )

    # Reconstruct the exact winget command line (`winget <subcommand> <args>`) once, so it can be
    # echoed as a trace when the caller passes -Verbose (like `set -x`) and reused for the failure
    # hint below. This is the raw command the function executes, not the X.Win* wrapper.
    $parts = @('winget', $Subcommand)
    foreach ($a in $ArgsArray) {
        $parts += if ($a -match '\s') { "`"$a`"" } else { $a }
    }
    $cmdLine = $parts -join ' '

    # When an X.Win* wrapper is called with -Verbose, $VerbosePreference='Continue' is set in the
    # caller's scope (the built-in common parameter on X.WinSe, or a custom switch mirrored onto
    # $VerbosePreference on the others). This scriptblock inherits that preference, so the actual
    # winget command is echoed before execution (like `set -x`).
    if ($VerbosePreference -ne 'SilentlyContinue') {
        Write-Host -ForegroundColor DarkGray "+ $cmdLine"
    }

    winget $Subcommand @ArgsArray
    $exitCode = $LASTEXITCODE
    if ($exitCode -ne 0) {
        if (Get-Command sudo -ErrorAction SilentlyContinue) {
            Write-Host -ForegroundColor Red ":( winget failed with exit code $exitCode. To retry with elevation, run:"
            Write-Host -ForegroundColor Cyan "    sudo $cmdLine"
        } else {
            Write-Host -ForegroundColor Red ":( winget failed with exit code $exitCode. To retry with elevation, run this in an elevated terminal:"
            Write-Host -ForegroundColor Cyan "    $cmdLine"
        }
    }
}

# Shared proxy helpers as script-level ScriptBlocks (not functions).
# Invisible to Get-Command/tab-completion, but reused by both X.GetSystemProxy
# and X.SetProxy (AGENTS.md: helpers shared across public functions live at
# script scope; only single-consumer helpers stay in-function as ScriptBlocks).
# Ensures an address is a complete URL with a scheme, so proxy consumers accept it.
$script:_EnsureProxyScheme_ = {
    param([string]$Address)
    if ([string]::IsNullOrWhiteSpace($Address)) { return $Address }
    if ($Address -match '^[a-zA-Z][a-zA-Z0-9+\-.]*://') { return $Address }
    return "http://$Address"
}

# Parses "http=...;https=..." or a single address into an @(http, https) array,
# normalizing bare host:port to a complete URL. Returns @($http, $https); index with [0]/[1].
$script:_ResolveProxy_ = {
    param([string]$ProxyString)
    $http = $null
    $https = $null

    if ($ProxyString -match '=') {
        # Format: http=addr1;https=addr2
        $parts = $ProxyString -split ';'
        foreach ($part in $parts) {
            if ($part -match '^(?<proto>http|https)=(?<addr>.+)$') {
                $proto = $Matches['proto']
                $addr = $Matches['addr']
                if ($proto -eq 'http') { $http = $addr }
                if ($proto -eq 'https') { $https = $addr }
            }
        }
        # Fallback: if only one protocol is present, the other inherits it
        if (-not $http -and $https) { $http = $https }
        if (-not $https -and $http) { $https = $http }
    } else {
        # Single address, used for both http and https
        $http = $ProxyString
        $https = $ProxyString
    }

    if ($http) { $http = & $script:_EnsureProxyScheme_ $http }
    if ($https) { $https = & $script:_EnsureProxyScheme_ $https }

    return ,($http, $https)
}

<#
.SYNOPSIS
    Accept a list of app IDs to update them via winget.

.PARAMETER Apps
    A list of app IDs.

.PARAMETER Verbose
    Print the exact winget command line before executing it (like `set -x`).
#>
function X.WinUp {
    param (
        [string[]]$Apps,
        [switch]$Verbose
    )

    # Mirror the -Verbose switch onto $VerbosePreference so $script:_InvokeWinget_ echoes the
    # winget command before running it (like `set -x`). These wrappers stay simple functions
    # (no [CmdletBinding()]) to preserve their existing positional binding.
    if ($Verbose) { $VerbosePreference = 'Continue' }

    if ($Apps.Count -eq 0) {
        & $script:_InvokeWinget_ "upgrade" @()
        return
    }

    foreach ($app in $Apps) {
        Write-Host -ForegroundColor Green ">>> Upgrading $app ..."
        if ($app.Contains(".")) {
            & $script:_InvokeWinget_ "upgrade" @("--id", $app, "--accept-package-agreements", "--accept-source-agreements", "--architecture", "x64", "--silent")
        } else {
            & $script:_InvokeWinget_ "upgrade" @($app, "--accept-package-agreements", "--accept-source-agreements", "--architecture", "x64", "--silent")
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
    When omitted, winget uses its default install location.

.PARAMETER Verbose
    Print the exact winget command line before executing it (like `set -x`).
#>
function X.WinIn {
    param (
        [string[]]$Apps,
        [string]$Location,
        [switch]$Verbose
    )

    # Mirror the -Verbose switch onto $VerbosePreference so $script:_InvokeWinget_ echoes the
    # winget command before running it (like `set -x`). This wrapper stays a simple function
    # (no [CmdletBinding()]) to preserve its existing positional binding.
    if ($Verbose) { $VerbosePreference = 'Continue' }

    # Derive an install location from the ARP entry that winget's "Local Identifier" line
    # (e.g. ARP\Machine\X86\{product-code}) points to. Some installers (Cangjie, QQ, ...)
    # never write InstallLocation, so winget list --details shows no location; their
    # uninstaller or icon executable usually lives inside the install directory instead.
    # MSI-based and burn-bundle installers are deliberately NOT derived from (msiexec
    # points at a system binary, Package Cache holds cached bundles), so they stay
    # unresolved. Returns $null when no ARP identifier is present, otherwise an
    # object with Found (identifier resolved), Location and Derived (location was inferred
    # from an executable path rather than read from InstallLocation).
    $resolveArpLocation = {
        param ($ListOutput)
        $arpPath = $null
        # Match the ARP path (ARP\Machine\X64\<id>) directly instead of the heading:
        # winget localizes the "Local Identifier:" label (e.g. zh-CN), but the value is
        # always ASCII, so matching it alone works on any language.
        if ($ListOutput -match 'ARP\\Machine\\X64\\([^\r\n]+)') {
            $arpPath = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\$($Matches[1].TrimEnd())"
        } elseif ($ListOutput -match 'ARP\\Machine\\X86\\([^\r\n]+)') {
            $arpPath = "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\$($Matches[1].TrimEnd())"
        } elseif ($ListOutput -match 'ARP\\User\\(?:X64\\|X86\\)?([^\r\n]+)') {
            # User-scope identifiers carry an architecture segment (ARP\User\X64\<name>),
            # but HKCU uninstall keys have no WOW6432Node split - drop it and use HKCU.
            $arpPath = "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\$($Matches[1].TrimEnd())"
        }
        if (-not $arpPath) { return $null }
        $resolved = [pscustomobject]@{ Found = $true; Location = $null; Derived = $false }
        $arp = Get-ItemProperty -LiteralPath $arpPath -ErrorAction SilentlyContinue
        if (-not $arp) { return $resolved }
        if ($arp.InstallLocation) {
            $resolved.Location = $arp.InstallLocation
            return $resolved
        }
        # Executable paths under "Package Cache" are cached burn bundles, and uninstallers
        # living in the Windows directory (System32\rundll32 et al.) say nothing about the
        # app's install directory - skip both. Prefer the uninstaller (often in the install
        # root or one level below it) over the icon (often in a bin\ subfolder).
        $windir = "$env:windir"
        $candidates = @()
        if ($arp.UninstallString -and $arp.UninstallString -notmatch '(?i)msiexec') {
            $un = $arp.UninstallString.Trim()
            if ($un -match '^"([^"]+)"') { $candidates += $Matches[1] }
            # Unquoted paths may contain spaces (e.g. C:\Program Files (x86)\Foo\uninstall.exe);
            # match up to ".exe" followed by whitespace or end of string so the whole path wins.
            elseif ($un -match '(?i)^(.+?\.exe)(?=\s|$)') { $candidates += $Matches[1] }
        }
        if ($arp.DisplayIcon) { $candidates += ($arp.DisplayIcon -replace ',\d+\s*$', '').Trim('"') }
        foreach ($cand in $candidates) {
            if ($cand -and $cand -notmatch '\\Package Cache\\' -and (Test-Path -LiteralPath $cand)) {
                $dir = Split-Path $cand -Parent
                if ($dir -and $dir.StartsWith($windir, [StringComparison]::OrdinalIgnoreCase)) { continue }
                $resolved.Location = $dir
                $resolved.Derived = $true
                break
            }
        }
        return $resolved
    }

    if ($Apps.Count -eq 0) {
        Write-Host -ForegroundColor Red "Empty array. Exiting..."
        return
    }

    foreach ($app in $Apps) {
        $wingetArgs = @("--accept-package-agreements", "--accept-source-agreements", "--architecture", "x64", "--silent")
        if ($app.Contains(".")) {
            if ($Location) {
                if (!(Test-Path $Location)) {
                    Write-Host -ForegroundColor Yellow "Warning: Location '$Location' does not exist, creating it..."
                    New-Item -Path $Location -ItemType Directory -Force | Out-Null
                }
                $parts = $app.Split(".", 2)
                $sub = $parts[1]
                # Guard the derived folder name: reject empty names and anything that could
                # escape $Location (path separators or ".."), falling back to the default location.
                if ([string]::IsNullOrEmpty($sub) -or $sub -match '[\\/:]' -or $sub -match '\.\.') {
                    Write-Host -ForegroundColor Yellow "Warning: app name '$sub' is unsafe for -Location; installing to default location."
                    $wingetArgs += @("--id", "$app")
                } else {
                    $dir = Join-Path $Location $sub
                    $dir = [System.IO.Path]::GetFullPath($dir)
                    Write-Host -ForegroundColor Green ">>> Installing $app -> $dir ..."
                    $wingetArgs += @("-l", "$dir", "--id", "$app")
                }
            } else {
                Write-Host -ForegroundColor Green ">>> Installing $app (default location) ..."
                $wingetArgs += @("--id", "$app")
            }
        } else {
            if ($Location) {
                Write-Host -ForegroundColor Yellow "Warning: -Location is ignored for non-dotted query '$app'."
            }
            Write-Host -ForegroundColor Green ">>> Installing $app (default location) ..."
            $wingetArgs += @("$app")
        }
        & $script:_InvokeWinget_ "install" $wingetArgs

        # Try to show the actual install location (only for dotted IDs where we have an exact --id).
        if ($app.Contains(".")) {
            $locationFound = $false
            $isInstalled = $false
            if ($VerbosePreference -ne 'SilentlyContinue') {
                Write-Host -ForegroundColor DarkGray "+ winget list --id $app --details"
            }
            $listOutput = winget list --id $app --details 2>$null | Out-String
            $installedLocation = $null
            if ($listOutput -match 'Installed Location:\s*([^\r\n]+)') {
                $installedLocation = $Matches[1].Trim()
            } elseif ((($listOutput -replace '\b[a-z][a-z0-9+.\-]*://[^\s;]*', '') -match '(?<![A-Za-z0-9])([A-Za-z]:[\\/][^\r\n]*)')) {
                # winget localizes the "Installed Location:" heading (e.g. zh-CN), so the
                # English label is absent; the value is still an absolute Windows path.
                # URL tokens are stripped first so a "C:/..." inside a URL cannot match.
                $installedLocation = $Matches[1].Trim()
            }
            if ($installedLocation) {
                Write-Host -ForegroundColor Cyan "    Installed Location: $installedLocation"
                $locationFound = $true
                $isInstalled = $true
            } else {
                # Fallback 1: derive the location from the ARP entry that winget's
                # "Local Identifier" line points to.
                $resolved = & $resolveArpLocation $listOutput
                if ($resolved) { $isInstalled = $true }
                if ($resolved -and $resolved.Location) {
                    $suffix = if ($resolved.Derived) { ' (derived)' } else { '' }
                    Write-Host -ForegroundColor Cyan "    Installed Location: $($resolved.Location)$suffix"
                    $locationFound = $true
                }
                if (-not $locationFound) {
                    # Fallback 2: search the registry uninstall keys by package name.
                    $pkgName = $app.Split(".", 2)[1]
                    $uninstallRegPaths = @(
                        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
                        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*",
                        "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*"
                    )
                    foreach ($regPath in $uninstallRegPaths) {
                        $found = Get-ItemProperty -Path $regPath -ErrorAction SilentlyContinue |
                            Where-Object { $_.DisplayName -like "*$pkgName*" -or $_.PSChildName -like "*$pkgName*" } |
                            Select-Object -First 1
                        if ($found) {
                            $isInstalled = $true
                            if ($found.InstallLocation) {
                                Write-Host -ForegroundColor Cyan "    Installed Location: $($found.InstallLocation)"
                                $locationFound = $true
                            }
                            break
                        }
                    }
                }
                # Only show the hint if the app is installed but we couldn't determine its location.
                if ($isInstalled -and -not $locationFound) {
                    Write-Host -ForegroundColor Yellow "Unable to determine install location. Try running:"
                    Write-Host -ForegroundColor Cyan "    winget list --id $app --details"
                }
            }
        }
    }
}

<#
.SYNOPSIS
    Accept a list of app IDs to uninstall them via winget.

.PARAMETER Apps
    A list of app IDs.

.PARAMETER Verbose
    Print the exact winget command line before executing it (like `set -x`).
#>
function X.WinRm {
    param (
        [string[]]$Apps,
        [switch]$Verbose
    )

    # Mirror the -Verbose switch onto $VerbosePreference so $script:_InvokeWinget_ echoes the
    # winget command before running it (like `set -x`). This wrapper stays a simple function
    # (no [CmdletBinding()]) to preserve its existing positional binding.
    if ($Verbose) { $VerbosePreference = 'Continue' }

    if ($Apps.Count -eq 0) {
        Write-Host -ForegroundColor Red "Empty array."
        return
    }

    foreach ($app in $Apps) {
        Write-Host -ForegroundColor Green ">>> Uninstalling $app ..."
        if ($app.Contains(".")) {
            & $script:_InvokeWinget_ "uninstall" @("--id", $app)
        } else {
            & $script:_InvokeWinget_ "uninstall" @($app)
        }
    }
}

<#
.SYNOPSIS
    Accept a pattern string and use it to find packages via winget.

.PARAMETER Apps
    A pattern string.

.PARAMETER Verbose
    Print the exact winget command line before executing it (like `set -x`).
#>
function X.WinSe {
    # Already advanced via [Parameter(Mandatory)], so -Verbose is the built-in common parameter:
    # passing it sets $VerbosePreference, which $script:_InvokeWinget_ inherits to echo the winget
    # command before running it (like `set -x`). No [CmdletBinding()] needed.
    param (
        [Parameter(Mandatory)]
        [string]$Ptn
    )

    # $Ptn is a search query (not an ID), so it is passed positionally rather than via --id,
    # matching the non-dotted branch of the other X.Win* wrappers.
    # NOTE: `winget search` does NOT accept --accept-package-agreements / --accept-source-agreements
    # (those are for install/upgrade/uninstall); passing them makes winget fail with a non-zero exit
    # code, which the helper would then misreport as a sudo-retry situation.
    & $script:_InvokeWinget_ "search" @($Ptn)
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
    Register the Xiaohe double pinyin scheme for Microsoft Pinyin if not already present.

.DESCRIPTION
    User-defined double pinyin schemes live under
    HKCU:\SOFTWARE\Microsoft\InputMethod\Settings\CHS as values named
    UserDefinedDoublePinyinScheme<N>, each formatted as: <Name>*<ver>*<sep>*<layout-data>.
    This function checks whether the Xiaohe layout is already registered by matching the
    scheme's layout content (the segment after the name) - NOT by name - so a Xiaohe scheme
    registered under any name is detected. If found, it reports the registered name.
    Otherwise it registers the layout as a new scheme named "XiaoHe".

    By default the function also makes Xiaohe the active double-pinyin scheme by writing
    the DoublePinyinScheme DWORD (10 + scheme index; index 10 is the first user-defined
    scheme). Pass -NoDefault to only register/report without changing the active scheme.

.PARAMETER NoDefault
    Register (if needed) and report, but do not change the DoublePinyinScheme selection.
#>
function X.RegisterXiaoHe {
    param (
        [switch]$NoDefault
    )
    $key = "HKCU:\SOFTWARE\Microsoft\InputMethod\Settings\CHS"
    # Xiaohe double-pinyin layout (name-independent content; the segment after the scheme name).
    $xiaoheLayout = '2*^*iuvdjhcwfg^xmlnpbksqszxkrltvyovt'

    if (-not (Test-Path $key)) {
        New-Item -Path $key -Force | Out-Null
    }

    $item = Get-ItemProperty -Path $key -ErrorAction SilentlyContinue
    $indices = @()
    $existingIndex = $null
    $existingName = $null
    if ($null -ne $item) {
        foreach ($prop in $item.PSObject.Properties) {
            if ($prop.Name -match '^UserDefinedDoublePinyinScheme(\d+)$') {
                $idx = [int]$Matches[1]
                $indices += $idx
                if ($null -eq $existingIndex) {
                    $val = [string]$prop.Value
                    $star = $val.IndexOf('*')
                    $content = if ($star -ge 0) { $val.Substring($star + 1) } else { '' }
                    if ($content -eq $xiaoheLayout) {
                        $existingIndex = $idx
                        $existingName = if ($star -ge 0) { $val.Substring(0, $star) } else { $val }
                    }
                }
            }
        }
    }

    # Make the scheme at the given index the active double-pinyin scheme.
    # The first user-defined scheme (index 0) maps to DoublePinyinScheme 10.
    $setDefault = {
        param($Key, $SchemeIndex)
        $dw = 10 + $SchemeIndex
        New-ItemProperty -Path $Key -Name 'DoublePinyinScheme' -Value $dw -PropertyType DWord -Force | Out-Null
        Write-Host -ForegroundColor Green "Set Xiaohe as the default double-pinyin scheme (DoublePinyinScheme = $dw)."
    }

    if ($null -ne $existingIndex) {
        Write-Host -ForegroundColor Green "Xiaohe double pinyin is already registered (name: $existingName)."
        if ($NoDefault) {
            Write-Host -ForegroundColor Yellow "Leaving the default double-pinyin scheme unchanged (-NoDefault)."
        } else {
            & $setDefault $key $existingIndex
        }
        return
    }

    # Pick the first free index so scheme indices stay contiguous.
    $n = 0
    while ($indices -contains $n) { $n++ }
    $valueName = "UserDefinedDoublePinyinScheme$n"
    New-ItemProperty -Path $key -Name $valueName -Value ("XiaoHe*" + $xiaoheLayout) -PropertyType String -Force | Out-Null
    Write-Host -ForegroundColor Green "Registered Xiaohe double pinyin as '$valueName' (name: XiaoHe)."

    if ($NoDefault) {
        Write-Host -ForegroundColor Yellow "Not setting it as the default double-pinyin scheme (-NoDefault)."
    } else {
        & $setDefault $key $n
    }
}

<#
.SYNOPSIS
    Read the current Windows system proxy configuration from the registry.

.DESCRIPTION
    Reads ProxyEnable, ProxyServer and ProxyOverride from
    HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings.
    Returns a hashtable with Enabled, HTTP, HTTPS and Override entries.
    Bare "host:port" addresses (as stored in the registry) are normalized to complete URLs
    ("http://host:port") so downstream consumers accept them.

.OUTPUTS
    System.Collections.Hashtable, or $null if the system proxy is disabled/misconfigured.

.EXAMPLE
    X.GetSystemProxy
    Returns the current system proxy configuration.
#>
function X.GetSystemProxy {
    # Proxy parsing is delegated to the shared $script:_ResolveProxy_ helper
    # (defined once at script scope, reused by X.SetProxy too).

    $regPath = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings"
    try {
        $enable = (Get-ItemProperty -Path $regPath -Name "ProxyEnable" -ErrorAction Stop).ProxyEnable
        if (-not $enable) { return $null }
        $server = (Get-ItemProperty -Path $regPath -Name "ProxyServer" -ErrorAction SilentlyContinue).ProxyServer
        if ([string]::IsNullOrEmpty($server)) { return $null }
        $override = (Get-ItemProperty -Path $regPath -Name "ProxyOverride" -ErrorAction SilentlyContinue).ProxyOverride

        $proxies = & $script:_ResolveProxy_ $server
        $http = $proxies[0]
        $https = $proxies[1]
        if (-not $http -and -not $https) { return $null }

        return @{ Enabled = $true; HTTP = $http; HTTPS = $https; Override = $override }
    } catch {
        Write-Host ":( Failed to read system proxy settings: $_" -ForegroundColor Red
        return $null
    }
}

<#
.SYNOPSIS
    Set HTTP_PROXY, HTTPS_PROXY and NO_PROXY environment variables for the current terminal session.

.DESCRIPTION
    By default, reads the configuration from the Windows system proxy settings (Internet Options)
    via X.GetSystemProxy. If -ProxyServer or -NoProxy is provided, the parameter values take precedence.
    Supports parsing proxy strings in the "http=...;https=..." format or as a single address.
    A bare "host:port" (as stored in the registry) is automatically prefixed with "http://"
    so that proxy consumers (curl, requests, Node, etc.) accept the value as a complete URL.
    The NO_PROXY separator is normalized to a standard comma (,).

.PARAMETER ProxyServer
    Optional. Manually specify the proxy server address.
    Format 1: a single address (e.g. "proxy.company.com:8080"), used for both HTTP and HTTPS.
    Format 2: protocol-specific (e.g. "http=http-proxy:8080;https=https-proxy:8443").
    Pass an empty string ("") to clear all proxy environment variables (system settings ignored).

.PARAMETER NoProxy
    Optional. List of hosts that bypass the proxy (comma or semicolon separated; normalized to commas).
    Pass an empty string ("") to clear NO_PROXY.

.EXAMPLE
    X.SetProxy
    Use the current system proxy settings.

.EXAMPLE
    X.SetProxy -ProxyServer "http=192.168.1.100:8080;https=192.168.1.100:8443"
    Use a custom proxy; NO_PROXY is read from the system (if any).

.EXAMPLE
    X.SetProxy -ProxyServer "proxy.mycorp.com:3128" -NoProxy "localhost,*.local,10.0.0.*"
    Fully custom proxy and bypass list.

.EXAMPLE
    X.SetProxy -ProxyServer "" -NoProxy ""
    Clear all proxy environment variables, ignoring system settings.
#>
function X.SetProxy {
    param (
        [string]$ProxyServer,
        [string]$NoProxy
    )

    # Proxy parsing is delegated to the shared $script:_ResolveProxy_ helper.
    # $sysProxy is read at most once per call (lazily, only when a section needs
    # the system fallback), so the default path no longer hits the registry twice.
    $sysProxy = $null
    $sysProxyRead = $false

    # ----- 1. Resolve HTTP_PROXY and HTTPS_PROXY -----
    $useCustomProxy = $PSBoundParameters.ContainsKey('ProxyServer')
    $httpProxy = $null
    $httpsProxy = $null

    if ($useCustomProxy) {
        if ([string]::IsNullOrEmpty($ProxyServer)) {
            Write-Host ":( User requested clearing proxy, removing HTTP_PROXY and HTTPS_PROXY." -ForegroundColor Red
            Remove-Item -Path Env:HTTP_PROXY -ErrorAction SilentlyContinue
            Remove-Item -Path Env:HTTPS_PROXY -ErrorAction SilentlyContinue
        } else {
            $proxies = & $script:_ResolveProxy_ $ProxyServer
            $httpProxy = $proxies[0]
            $httpsProxy = $proxies[1]
            if (-not $httpProxy -and -not $httpsProxy) {
                Write-Host ":( Unable to parse -ProxyServer value: '$ProxyServer'; no proxy variables set." -ForegroundColor Red
                Remove-Item -Path Env:HTTP_PROXY -ErrorAction SilentlyContinue
                Remove-Item -Path Env:HTTPS_PROXY -ErrorAction SilentlyContinue
            }
        }
    } else {
        $sysProxy = X.GetSystemProxy
        $sysProxyRead = $true
        if ($sysProxy -and $sysProxy.Enabled) {
            $httpProxy = $sysProxy.HTTP
            $httpsProxy = $sysProxy.HTTPS
        } else {
            Write-Host ":( System proxy is not enabled or not configured; clearing proxy variables." -ForegroundColor Red
            Remove-Item -Path Env:HTTP_PROXY -ErrorAction SilentlyContinue
            Remove-Item -Path Env:HTTPS_PROXY -ErrorAction SilentlyContinue
        }
    }

    if ($httpProxy) {
        $env:HTTP_PROXY = $httpProxy
        Write-Host ":) Set HTTP_PROXY = $httpProxy" -ForegroundColor Green
    }
    if ($httpsProxy) {
        $env:HTTPS_PROXY = $httpsProxy
        Write-Host ":) Set HTTPS_PROXY = $httpsProxy" -ForegroundColor Green
    }

    # ----- 2. Resolve NO_PROXY -----
    $useCustomNoProxy = $PSBoundParameters.ContainsKey('NoProxy')
    if ($useCustomNoProxy) {
        if ([string]::IsNullOrEmpty($NoProxy)) {
            Write-Host "User requested clearing NO_PROXY." -ForegroundColor Yellow
            Remove-Item -Path Env:NO_PROXY -ErrorAction SilentlyContinue
        } else {
            $noProxyFormatted = $NoProxy -replace ';', ',' -replace '\s+', ''
            $env:NO_PROXY = $noProxyFormatted
            Write-Host ":) Set NO_PROXY = $noProxyFormatted" -ForegroundColor Green
        }
    } else {
        # Read system settings only if section 1 didn't already (i.e. a custom
        # -ProxyServer was given but -NoProxy was not).
        if (-not $sysProxyRead) {
            $sysProxy = X.GetSystemProxy
            $sysProxyRead = $true
        }
        if ($sysProxy -and $sysProxy.Enabled -and $sysProxy.Override) {
            $noProxyFormatted = $sysProxy.Override -replace ';', ',' -replace '\s+', ''
            $env:NO_PROXY = $noProxyFormatted
            Write-Host ":) Set NO_PROXY = $noProxyFormatted (from system)" -ForegroundColor Green
        } else {
            Remove-Item -Path Env:NO_PROXY -ErrorAction SilentlyContinue
        }
    }
}

<#
.SYNOPSIS
    Unset HTTP_PROXY, HTTPS_PROXY and NO_PROXY environment variables for the current terminal session.

.DESCRIPTION
    Removes the proxy-related environment variables from the current PowerShell session
    and reports which ones were actually set. This is the dedicated counterpart to X.SetProxy
    for clearing the shell's proxy environment: unlike X.SetProxy -ProxyServer "" -NoProxy "",
    it does not consult system proxy settings - it simply removes whichever of the three
    variables are currently set.

.EXAMPLE
    X.UnsetProxy
    Clears the proxy environment variables in the current shell.
#>
function X.UnsetProxy {
    $cleared = @()
    foreach ($name in 'HTTP_PROXY', 'HTTPS_PROXY', 'NO_PROXY') {
        if (Test-Path "Env:$name") {
            Remove-Item -Path "Env:$name" -ErrorAction SilentlyContinue
            $cleared += $name
        }
    }
    if ($cleared.Count -gt 0) {
        foreach ($name in $cleared) {
            Write-Host ":) Removed $name" -ForegroundColor Green
        }
    } else {
        Write-Host "No proxy environment variables were set." -ForegroundColor Yellow
    }
}

# X.SelfUpdate - fast-forward pull for the yo-scripts repo, with safety guards.
#
# Repo location comes from $env:YO_SCRIPTS_HOME, which the entry point sets to
# the repo root when the profile is loaded. Guards: refuse to pull if tracked
# files have local changes or the branch has no upstream, and always use
# --ff-only so updating is a single, predictable step. Runs with `git -C` so
# the caller's CWD is never changed.
function X.SelfUpdate {
    $repoRoot = $env:YO_SCRIPTS_HOME
    if (-not $repoRoot -or -not (Test-Path -LiteralPath (Join-Path $repoRoot '.git'))) {
        Write-Host -ForegroundColor Red ':( YO_SCRIPTS_HOME is not set or does not point to a git repo.'
        Write-Host -ForegroundColor Cyan '    Load the yo-scripts profile first; it sets this from its location.'
        return
    }

    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        Write-Host -ForegroundColor Red ':( git is not found in PATH. Install Git for Windows and retry.'
        return
    }

    $branch = git -C $repoRoot rev-parse --abbrev-ref HEAD 2>&1
    if ($LASTEXITCODE -ne 0) {
        Write-Host -ForegroundColor Red (':( Failed to determine current branch: ' + $branch)
        return
    }
    Write-Host -ForegroundColor Cyan ('Repo:   ' + $repoRoot)
    Write-Host -ForegroundColor Cyan ('Branch: ' + $branch)

    # Require an upstream so git pull knows where to fetch from.
    $null = git -C $repoRoot rev-parse --verify --quiet '@{u}'
    if ($LASTEXITCODE -ne 0) {
        Write-Host -ForegroundColor Red (':( Branch ' + $branch + ' has no upstream configured.')
        Write-Host -ForegroundColor Red ('    Set one with: git -C ' + $repoRoot + ' branch --set-upstream-to origin/' + $branch)
        return
    }

    # Refuse to pull if tracked files have local changes (untracked files don't block pull).
    $dirty = $false
    $null = git -C $repoRoot diff --quiet
    if ($LASTEXITCODE -ne 0) { $dirty = $true }
    $null = git -C $repoRoot diff --cached --quiet
    if ($LASTEXITCODE -ne 0) { $dirty = $true }
    if ($dirty) {
        Write-Host -ForegroundColor Red ':( Working tree has uncommitted changes; refusing to pull.'
        Write-Host -ForegroundColor Cyan '    Commit, stash, or revert them first. Current status:'
        & git -C $repoRoot status --porcelain | ForEach-Object {
            Write-Host -ForegroundColor Yellow ('    ' + $_)
        }
        return
    }

    $before = git -C $repoRoot rev-parse HEAD
    Write-Host -ForegroundColor Cyan 'Pulling (fast-forward only)...'

    git -C $repoRoot pull --ff-only
    $pullExit = $LASTEXITCODE
    $after = git -C $repoRoot rev-parse HEAD

    if ($pullExit -ne 0) {
        Write-Host -ForegroundColor Red (':( git pull failed (exit ' + $pullExit + '). The branch may have diverged; resolve manually.')
        return
    }
    if ($before -eq $after) {
        Write-Host -ForegroundColor Green ':) Already up to date.'
    } else {
        $count = git -C $repoRoot rev-list --count ($before + '..' + $after)
        $newHead = git -C $repoRoot log -1 --oneline
        $s = if ($count -eq 1) { '' } else { 's' }
        Write-Host -ForegroundColor Green (':) Updated (fast-forwarded ' + $count + ' commit' + $s + ').')
        Write-Host -ForegroundColor Green ('    HEAD: ' + $newHead)
    }
}
