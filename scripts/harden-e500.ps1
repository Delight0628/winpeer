# ============================================================
#  在【E500】上运行 —— 需要管理员权限
#  前提：OpenSSH Server 已经装完（终端出现 完成: sshd=Running）
#  作用：安全加固，把暴露面从“整个局域网”缩到“只有笔记本”
#
#  加固项：
#   - SSH 22 只允许笔记本 192.168.18.111
#   - SMB 445 只允许笔记本 192.168.18.111
#   - 关闭 SMB1、开启 SMB 签名、禁用 Guest
#   - 账户锁定 5 次 / 15 分钟
# ============================================================

$ErrorActionPreference = 'Continue'
Start-Transcript -Path 'D:\e500-harden.log' -Force | Out-Null

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host "!! 未提权，中止" -ForegroundColor Red
    Stop-Transcript | Out-Null
    return
}
Write-Host "OK 已提权" -ForegroundColor Green

$peer = '192.168.18.111'   # 笔记本的 IP

Write-Host "[1/5] SSH 仅允许笔记本 ..." -ForegroundColor Cyan
Get-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -ErrorAction SilentlyContinue |
    Remove-NetFirewallRule -ErrorAction SilentlyContinue
New-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -DisplayName 'OpenSSH Server (sshd)' `
    -Enabled True -Direction Inbound -Protocol TCP -Action Allow `
    -LocalPort 22 -RemoteAddress $peer | Out-Null
Write-Host "    22 仅放行 $peer"

Write-Host "[2/5] SMB 仅允许笔记本 ..." -ForegroundColor Cyan
Get-NetFirewallRule -DisplayGroup "文件和打印机共享" -ErrorAction SilentlyContinue |
    Where-Object { $_.Direction -eq 'Inbound' -and $_.DisplayName -like '*SMB-In*' } |
    Disable-NetFirewallRule -ErrorAction SilentlyContinue
if (Get-NetFirewallRule -Name 'Trae-SMB-In' -ErrorAction SilentlyContinue) {
    Remove-NetFirewallRule -Name 'Trae-SMB-In'
}
New-NetFirewallRule -Name 'Trae-SMB-In' -DisplayName 'Trae SMB In (laptop only)' `
    -Enabled True -Direction Inbound -Protocol TCP -Action Allow `
    -LocalPort 445 -RemoteAddress $peer | Out-Null
Write-Host "    445 仅放行 $peer"

Write-Host "[3/5] SMB 协议加固 ..." -ForegroundColor Cyan
Set-SmbServerConfiguration -EnableSMB1Protocol $false -RequireSecuritySignature $true -Force -ErrorAction SilentlyContinue
Set-SmbClientConfiguration -EnableInsecureGuestLogons $false -RequireSecuritySignature $true -Force -ErrorAction SilentlyContinue
Disable-LocalUser -Name 'Guest' -ErrorAction SilentlyContinue
Write-Host "    已关 SMB1、已开签名、已禁用 Guest"

Write-Host "[4/5] 账户锁定策略 ..." -ForegroundColor Cyan
net accounts /lockoutthreshold:5 /lockoutduration:15 /lockoutwindow:15 | Out-Null
Write-Host "    5 次失败锁 15 分钟"

Write-Host "[5/5] 结果 ..." -ForegroundColor Cyan
Write-Host "SSHD  : $((Get-Service sshd -ErrorAction SilentlyContinue).Status)"
Write-Host "RULE22: $((Get-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -ErrorAction SilentlyContinue).Enabled)"
Write-Host "RULE445: $((Get-NetFirewallRule -Name 'Trae-SMB-In' -ErrorAction SilentlyContinue).Enabled)"
Write-Host "============ 完成 ============" -ForegroundColor Green

Stop-Transcript | Out-Null
