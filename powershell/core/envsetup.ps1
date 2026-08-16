$env:HF_ENDPOINT="https://hf-mirror.com"
$env:RUSTUP_DIST_SERVER="https://mirrors.tuna.tsinghua.edu.cn/rustup"
$env:RUSTUP_UPDATE_ROOT="https://mirrors.tuna.tsinghua.edu.cn/rustup/rustup"

# Prepend ~\.local\bin once; re-dot-sourcing must not accumulate duplicates.
# Dedupe on a case-insensitive key (Windows paths are case-insensitive) while keeping
# each entry's original casing.
$localBin = Join-Path $env:USERPROFILE '.local\bin'
if (Test-Path -LiteralPath $localBin) {
    $seen = @{}
    $deduped = foreach ($entry in (($localBin + ';' + $env:Path) -split ';')) {
        if (-not $entry) { continue }
        $key = $entry.TrimEnd('\').ToLowerInvariant()
        if (-not $seen.ContainsKey($key)) {
            $seen[$key] = $true
            $entry
        }
    }
    $env:Path = $deduped -join ';'
}
