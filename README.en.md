# yo-scripts

[中文](README.md) | English

A collection of personal PowerShell configuration scripts.

## Project Overview

yo-scripts is a set of scripts designed to personalize your PowerShell environment, including commonly used aliases, environment configurations, and custom functions to enhance command-line productivity.

## Contents

- **Microsoft.PowerShell_profile.ps1** - Entry point (PSReadLine setup + loads the other scripts)
- **core/** - Subfolder of core scripts, auto-loaded by the entry point (every `*.ps1` file it contains):
  - **aliases.ps1** - Custom command aliases
  - **envsetup.ps1** - Environment variable setup
  - **functions.ps1** - Custom PowerShell functions

## Usage

### Option 1: One-line source (recommended)

After cloning the repo, add a single line to your PowerShell profile `$PROFILE` (run `echo $PROFILE` to see its path; create the file if it does not exist; replace `<repo-path>` with the absolute path to the repo):

```powershell
. "<repo-path>\powershell\Microsoft.PowerShell_profile.ps1"
```

This entry point auto-loads the core scripts under the repo's `core/` subfolder, and loads machine-local scripts under `.completions/` and `.profiles/` from next to `$PROFILE` when present. The repo can live anywhere - no need to copy the repo's scripts into `$PROFILE`'s directory.

### Option 2: Load individual scripts manually

```powershell
cd <repo-path>
. .\powershell\core\envsetup.ps1
. .\powershell\core\aliases.ps1
. .\powershell\core\functions.ps1
```

## License

MIT License
