# yo-scripts

A collection of personal PowerShell configuration scripts.

## Project Overview

yo-scripts is a set of scripts designed to personalize your PowerShell environment, including commonly used aliases, environment configurations, and custom functions to enhance command-line productivity.

## Contents

- **Microsoft.PowerShell_profile.ps1** - PowerShell startup configuration
- **aliases.ps1** - Custom command aliases
- **envsetup.ps1** - Environment variable setup
- **functions.ps1** - Custom PowerShell functions

## Usage

Copy the script files to the PowerShell configuration directory to use them.

```powershell
# Copy to the user's PowerShell configuration directory
# PowerShell 5: $HOME\Documents\WindowsPowerShell\
# PowerShell 7: $HOME\Documents\PowerShell\
```

Alternatively, load the scripts directly in PowerShell:

```powershell
. .\powershell\envsetup.ps1
. .\powershell\aliases.ps1
. .\powershell\functions.ps1
```

## License

MIT License