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
        Write-Error "Failed to get active scheme GUID"
        return
    }
    switch ($PSCmdlet.ParameterSetName) {
        'Hours' { $timeout = $Hours * 60 * 60 }
        'Minutes' { $timeout = $Minutes * 60 }
        'Seconds' { $timeout = $Seconds }
        'Show' {
            $output = powercfg /QUERY $guid SUB_SLEEP STANDBYIDLE
            return
        }
        Default {
            Write-Error "Please use -Set and specify -Hours, -Minutes, or -Seconds"
            return
        }
    }
    powercfg /SETACVALUEINDEX $guid SUB_SLEEP STANDBYIDLE $timeout
}