# 本机提权修复：放行 Tailscale 来源 + 用 Tailscale 地址重映射盘符
# 由 fix-local.cmd 自动提权后调用
$ErrorActionPreference = 'Continue'
$peerTs = '100.98.122.97'
$peerLan = '192.168.18.203'
$u = 'trae'
$p = 'Trae@E500-2026'

Write-Host '[1] 放行 Tailscale 来源的 445' -ForegroundColor Cyan
$existing = Get-NetFirewallRule -Name 'WinPeer-SMB-In' -ErrorAction SilentlyContinue
if ($existing) {
    Set-NetFirewallRule -Name 'WinPeer-SMB-In' -RemoteAddress @($peerLan, $peerTs) -ErrorAction Stop
    Write-Host '    已更新现有规则'
} else {
    New-NetFirewallRule -Name 'WinPeer-SMB-In' -DisplayName 'WinPeer SMB In' -Enabled True `
        -Direction Inbound -Protocol TCP -Action Allow -LocalPort 445 `
        -RemoteAddress @($peerLan, $peerTs) -ErrorAction Stop | Out-Null
    Write-Host '    已新建规则'
}
$af = Get-NetFirewallRule -Name 'WinPeer-SMB-In' | Get-NetFirewallAddressFilter
Write-Host ('    当前放行: ' + (($af.RemoteAddress) -join ' | '))

Write-Host '[2] 用 Tailscale 地址重映射盘符' -ForegroundColor Cyan
foreach ($m in @(@{D='Z';S='peer-c'}, @{D='Y';S='peer-d'}, @{D='X';S='peer-e'})) {
    & net use ('{0}:' -f $m.D) /delete /y 2>$null | Out-Null
    & net use ('{0}:' -f $m.D) ('\\{0}\{1}' -f $peerTs, $m.S) /user:$u $p /persistent:yes 2>$null | Out-Null
    if (Test-Path ('{0}:\' -f $m.D)) {
        Write-Host ('    {0}: -> \\{1}\{2}  OK' -f $m.D, $peerTs, $m.S) -ForegroundColor Green
    } else {
        Write-Host ('    {0}: -> \\{1}\{2}  FAIL' -f $m.D, $peerTs, $m.S) -ForegroundColor Red
    }
}

Write-Host '[3] 允许 E500 经 Tailscale 反向访问本机' -ForegroundColor Cyan
foreach ($n in @('laptop-c','laptop-d')) {
    $d = Get-SmbShare -Name $n -ErrorAction SilentlyContinue
    if ($d) { Write-Host ('    共享 {0} 已存在' -f $n) } else { Write-Host ('    共享 {0} 不存在' -f $n) -ForegroundColor Yellow }
}

Write-Host ''
Write-Host '完成。' -ForegroundColor Green
