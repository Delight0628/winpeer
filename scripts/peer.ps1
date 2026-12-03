# ============================================================
#  WinPeer 日常入口（不需要管理员权限）
#
#  .\peer.ps1 -Map                     把远端三个盘映射成本地 Z: Y: X:
#  .\peer.ps1 -Command "node -v"       在远端执行命令，用它的 CPU
#  .\peer.ps1 -Info                    查看远端硬件与运行时
#
#  传输走 PsExec over SMB(445)，不依赖 WinRM，因此本机无需提权。
#  PsExec64.exe 放在仓库根的 .tools\ 下（已被 gitignore）。
# ============================================================
param(
    [switch]$Map,
    [string]$Command,
    [switch]$Info
)

$ErrorActionPreference = 'Continue'
$root = Split-Path $PSScriptRoot -Parent
$cfgPath = Join-Path $root 'config.ps1'
if (-not (Test-Path $cfgPath)) {
    Write-Host '缺少 config.ps1，请从 config.example.ps1 复制一份并填写。' -ForegroundColor Red
    return
}
. $cfgPath
$c = $Config

$psExec = Join-Path $root '.tools\PsExec64.exe'
if (-not (Test-Path $psExec)) {
    Write-Host ('缺少 PsExec: ' + $psExec) -ForegroundColor Red
    Write-Host '下载: https://live.sysinternals.com/PsExec64.exe  放到 .tools\ 下即可'
    return
}

function Invoke-Peer {
    param([string]$Script)
    & $psExec -accepteula -nobanner -n 180 ('\\' + $c.PeerIP) -u $c.PeerUser -p $c.PeerPass -s `
        powershell -NoProfile -ExecutionPolicy Bypass -Command $Script 2>$null
}

if ($Map) {
    Write-Host ('映射远端磁盘 ' + $c.PeerIP) -ForegroundColor Cyan
    foreach ($s in $c.PeerShares) {
        if (-not $s.Drive) { continue }
        $unc = '\\{0}\{1}' -f $c.PeerIP, $s.Name
        & net use ('{0}:' -f $s.Drive) /delete /y 2>$null | Out-Null
        & net use ('{0}:' -f $s.Drive) $unc /user:$($c.PeerUser) $c.PeerPass /persistent:yes 2>$null | Out-Null
        if (Test-Path ('{0}:\' -f $s.Drive)) {
            Write-Host ('    {0}: -> {1}   OK' -f $s.Drive, $unc) -ForegroundColor Green
        } else {
            Write-Host ('    {0}: -> {1}   FAIL' -f $s.Drive, $unc) -ForegroundColor Red
        }
    }
}

if ($Command) {
    Invoke-Peer -Script $Command
}

if ($Info) {
    Write-Host ('远端 ' + $c.PeerIP) -ForegroundColor Cyan
    Write-Host ('  主机   : ' + (Invoke-Peer -Script 'hostname'))
    Write-Host ('  node   : ' + (Invoke-Peer -Script 'node -v'))
    Write-Host ('  内存GB : ' + (Invoke-Peer -Script '(Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory/1GB'))
    Write-Host ('  CPU    : ' + (Invoke-Peer -Script '(Get-CimInstance Win32_Processor)[0].Name'))
}

if (-not $Map -and -not $Command -and -not $Info) {
    Write-Host '用法:'
    Write-Host '  .\peer.ps1 -Map                    映射远端磁盘到 Z: Y: X:'
    Write-Host '  .\peer.ps1 -Command "node -v"      在远端执行命令'
    Write-Host '  .\peer.ps1 -Info                   查看远端硬件与运行时'
}
