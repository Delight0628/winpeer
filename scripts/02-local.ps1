#Requires -RunAsAdministrator
# ============================================================
#  WinPeer 步骤 2 —— 在【本机】执行（需管理员）
#  作用：建反向访问账户、开放本机磁盘、防火墙白名单、加固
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

Write-Host ('[1/4] 创建反向访问账户 ' + $c.LocalUser) -ForegroundColor Cyan
if (Get-LocalUser -Name $c.LocalUser -ErrorAction SilentlyContinue) {
    Set-LocalUser -Name $c.LocalUser -Password (ConvertTo-SecureString $c.LocalPass -AsPlainText -Force)
    Write-Host '    账户已存在，已重置密码'
} else {
    New-LocalUser -Name $c.LocalUser -Password (ConvertTo-SecureString $c.LocalPass -AsPlainText -Force) `
        -PasswordNeverExpires -Description 'WinPeer reverse access' | Out-Null
    Write-Host '    已新建账户'
}

Write-Host '[2/4] 开放本机磁盘共享' -ForegroundColor Cyan
foreach ($s in $c.LocalShares) {
    if (Get-SmbShare -Name $s.Name -ErrorAction SilentlyContinue) {
        Remove-SmbShare -Name $s.Name -Force
    }
    New-SmbShare -Name $s.Name -Path $s.Path -FullAccess $c.LocalUser -ErrorAction SilentlyContinue | Out-Null
    $grant = $c.LocalUser + ':(OI)(CI)M'
    & icacls $s.Path /grant $grant | Out-Null
    Write-Host ('    ' + $s.Name + '  ->  ' + $s.Path)
}

Write-Host '[3/4] 防火墙：SMB 只允许远端 IP' -ForegroundColor Cyan
Get-NetFirewallRule -Name 'FPS-SMB-In-TCP*' -ErrorAction SilentlyContinue |
    Disable-NetFirewallRule -ErrorAction SilentlyContinue
if (Get-NetFirewallRule -Name 'WinPeer-SMB-In' -ErrorAction SilentlyContinue) {
    Remove-NetFirewallRule -Name 'WinPeer-SMB-In'
}
New-NetFirewallRule -Name 'WinPeer-SMB-In' -DisplayName 'WinPeer SMB In (peer only)' `
    -Enabled True -Direction Inbound -Protocol TCP -Action Allow `
    -LocalPort 445 -RemoteAddress $c.PeerIP | Out-Null
Write-Host ('    445 仅放行 ' + $c.PeerIP)

Write-Host '[4/4] 安全加固' -ForegroundColor Cyan
Set-SmbClientConfiguration -EnableInsecureGuestLogons $false -RequireSecuritySignature $true -Force -ErrorAction SilentlyContinue
Set-SmbServerConfiguration -EnableSMB1Protocol $false -RequireSecuritySignature $true -Force -ErrorAction SilentlyContinue
Disable-LocalUser -Name 'Guest' -ErrorAction SilentlyContinue
net accounts /lockoutthreshold:5 /lockoutduration:15 /lockoutwindow:15 | Out-Null
Write-Host '    SMB1 已关 / 签名已开 / Guest 已禁 / 锁定 5 次 15 分钟'

Write-Host ''
Write-Host '完成。本机已就绪。' -ForegroundColor Green
