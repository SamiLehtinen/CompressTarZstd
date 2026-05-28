<#
  CompressTarZstd.ps1
    .\CompressTarZstd.ps1        # install
    .\CompressTarZstd.ps1 -u     # uninstall
#>
param([switch]$u)

$RegPath = 'HKCU:\Software\Classes\Directory\shell\CompressTarZstd'

if ($u) {
    Remove-Item -Path $RegPath -Recurse -Force -ErrorAction SilentlyContinue
    Write-Output "Uninstalled 'Compress to tar.zst'."
    return
}

# ---------- payload that runs on right-click ----------
$ScriptBody = @'
$ErrorActionPreference = 'Stop'
$log = Join-Path $env:TEMP 'CompressTarZstd.log'

# rotate at 1 MB, keep one old copy
try {
    if ((Test-Path -LiteralPath $log) -and ((Get-Item -LiteralPath $log).Length -gt 1MB)) {
        $old = "$log.1"
        if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Force }
        Move-Item -LiteralPath $log -Destination $old -Force
    }
} catch {}

function L($m) {
    "$([DateTime]::Now.ToString('HH:mm:ss.fff'))  $m" |
        Out-File -FilePath $log -Append -Encoding UTF8
}

try {
    L "=== start ==="
    L "PSVersion : $($PSVersionTable.PSVersion)"
    L "CTZ_PATH  : [$env:CTZ_PATH]"

    $p = $env:CTZ_PATH
    if ([string]::IsNullOrWhiteSpace($p)) { throw "CTZ_PATH was empty." }

    if ($p.StartsWith('"') -and $p.EndsWith('"')) {
        $p = $p.Substring(1, $p.Length - 2)
    }
    $p = $p.TrimEnd('\')
    L "cleaned   : [$p]"

    if (-not (Test-Path -LiteralPath $p)) { throw "Path not found: $p" }

    # .NET path API — avoids the PS 5.1 "Split-Path -LiteralPath -Leaf"
    # parameter-set resolution bug.
    $parent = [System.IO.Path]::GetDirectoryName($p)
    $leaf   = [System.IO.Path]::GetFileName($p)
    if ([string]::IsNullOrEmpty($parent)) {
        $it = Get-Item -LiteralPath $p
        $parent = $it.PSDrive.Root
        $leaf   = $it.Name
    }
    L "parent=[$parent]  leaf=[$leaf]"

    $archive = Join-Path $parent "$leaf.tar.zst"
    L "archive   : [$archive]"

    # cd INTO the folder, archive "." -> entries are ./file (no leaf/ prefix)
    Set-Location -LiteralPath $p
    L "cwd       : $(Get-Location)"

    & tar.exe -a -cf $archive "." 2>&1 | ForEach-Object { L "tar> $_" }
    L "exit code : $LASTEXITCODE"
    if ($LASTEXITCODE -ne 0) { throw "tar.exe failed with exit $LASTEXITCODE" }

    L "=== success ==="
    # success: drop the log so TEMP stays clean and stale-cleanup works naturally
    Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
}
catch {
    L "ERROR: $_"
    L $_.ScriptStackTrace
    Start-Sleep -Seconds 5
}
'@

# ---------- encode + register ----------
$Bytes   = [System.Text.Encoding]::Unicode.GetBytes($ScriptBody)
$Encoded = [Convert]::ToBase64String($Bytes)

# %1 is shipped through env var CTZ_PATH so PowerShell's argument parser
# never sees the path -> zero quoting issues with apostrophes, spaces, etc.
$Cmd = 'cmd.exe /c set "CTZ_PATH=%1" && powershell.exe -NoProfile -WindowStyle Hidden -EncodedCommand ' + $Encoded

New-Item -Path $RegPath -Force | Out-Null
Set-ItemProperty -Path $RegPath -Name '(Default)' -Value 'Compress to tar.zst'
Set-ItemProperty -Path $RegPath -Name 'Icon'      -Value 'shell32.dll,45'

$CmdKey = "$RegPath\command"
New-Item -Path $CmdKey -Force | Out-Null
Set-ItemProperty -Path $CmdKey -Name '(Default)' -Value $Cmd

Write-Output "Installed 'Compress to tar.zst' context-menu entry."
