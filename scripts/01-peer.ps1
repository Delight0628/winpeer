#Requires -RunAsAdministrator
# ============================================================
#  WinPeer 步骤 1 —— 在【远端主机】执行（需管理员）
#  作用：启用 WinRM、开放磁盘共享、建立交换目录、加固
# ============================================================

$ErrorActionPreference = 'Continue'
$root = Split-Path $PSScriptRoot -Parent
$cfgPath = Join-Path $root 'config.ps1'
if (-not (Test-Path $cfgPath)) {
    Write-Host '缺少 config.ps1，请从 config.example.ps1 复制一份并填写。' -ForegroundColor Red
    return
}
. $cfgPath
$c = $Config

Write-Host ('[1/4] 启用 WinRM  (端口 ' + $c.WinRMPort + ')') -ForegroundColor Cyan
Enable-PSRemoting -Force -SkipNetworkProfileCheck -ErrorAction SilentlyContinue | Out-Null
Write-Host ('    WinRM = ' + (Get-Service WinRM -ErrorAction SilentlyContinue).Status)

Write-Host '[2/4] 开放磁盘共享' -ForegroundColor Cyan
foreach ($s in $c.PeerShares) {
    if (-not (Test-Path $s.Path)) {
        Write-Host ('    跳过，路径不存在: ' + $s.Path) -ForegroundColor DarkYellow
        continue
    }
    if (Get-SmbShare -Name $s.Name -ErrorAction SilentlyContinue) {
        Remove-SmbShare -Name $s.Name -Force
    }
    New-SmbShare -Name $s.Name -Path $s.Path -FullAccess $c.PeerUser -ErrorAction SilentlyContinue | Out-Null
    Write-Host ('    ' + $s.Name + '  ->  ' + $s.Path)
}

Write-Host '[3/4] 建立脚本与日志交换目录' -ForegroundColor Cyan
New-Item -ItemType Directory -Force -Path $c.PeerWorkPath | Out-Null
if (Get-SmbShare -Name $c.PeerWorkShare -ErrorAction SilentlyContinue) {
    Remove-SmbShare -Name $c.PeerWorkShare -Force
}
New-SmbShare -Name $c.PeerWorkShare -Path $c.PeerWorkPath -FullAccess $c.PeerUser -ErrorAction SilentlyContinue | Out-Null
Write-Host ('    ' + $c.PeerWorkShare + '  ->  ' + $c.PeerWorkPath)

Write-Host '[4/4] 安全加固' -ForegroundColor Cyan
# WinRM 只允许本机 IP
Get-NetFirewallRule -Name 'WINRM-HTTP-In-TCP*' -ErrorAction SilentlyContinue |
    Set-NetFirewallRule -RemoteAddress $c.LocalIP -ErrorAction SilentlyContinue
# 关掉系统默认的全地址 SMB 入站，改为只允许本机 IP
Get-NetFirewallRule -Name 'FPS-SMB-In-TCP*' -ErrorAction SilentlyContinue |
    Disable-NetFirewallRule -ErrorAction SilentlyContinue
if (Get-NetFirewallRule -Name 'WinPeer-SMB-In' -ErrorAction SilentlyContinue) {
    Remove-NetFirewallRule -Name 'WinPeer-SMB-In'
}
New-NetFirewallRule -Name 'WinPeer-SMB-In' -DisplayName 'WinPeer SMB In (peer only)' `
    -Enabled True -Direction Inbound -Protocol TCP -Action Allow `
    -LocalPort 445 -RemoteAddress $c.LocalIP | Out-Null
Set-SmbServerConfiguration -EnableSMB1Protocol $false -RequireSecuritySignature $true -Force -ErrorAction SilentlyContinue
Set-SmbClientConfiguration -EnableInsecureGuestLogons $false -RequireSecuritySignature $true -Force -ErrorAction SilentlyContinue
Disable-LocalUser -Name 'Guest' -ErrorAction SilentlyContinue
net accounts /lockoutthreshold:5 /lockoutduration:15 /lockoutwindow:15 | Out-Null
Write-Host '    SMB1 已关 / 签名已开 / Guest 已禁 / 锁定 5 次 15 分钟'

Write-Host ''
Write-Host '完成。远端已就绪。' -ForegroundColor Green
