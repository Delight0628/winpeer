#Requires -RunAsAdministrator
# ============================================================
#  WinPeer 步骤 3 —— 在【本机】执行（需管理员）
#  作用：把远端主机加入 WinRM 客户端信任列表
#        没有这一步，Windows 会以"无法验证服务器身份"拒绝连接
# ============================================================

$ErrorActionPreference = 'Continue'
$root = Split-Path $PSScriptRoot -Parent
$cfgPath = Join-Path $root 'config.ps1'
if (-not (Test-Path $cfgPath)) {
    Write-Host '缺少 config.ps1' -ForegroundColor Red
    return
}
. $cfgPath
$c = $Config

Start-Transcript -Path (Join-Path $root 'logs\trust.log') -Force | Out-Null

$cur = (Get-Item WSMan:\localhost\Client\TrustedHosts -ErrorAction SilentlyContinue).Value
$list = @()
if ($cur) { $list = $cur -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ } }
if ($list -notcontains $c.PeerIP) { $list += $c.PeerIP }

Set-Item WSMan:\localhost\Client\TrustedHosts -Value ($list -join ',') -Force
$now = (Get-Item WSMan:\localhost\Client\TrustedHosts).Value
Write-Host ('TrustedHosts = ' + $now)

if ($now -like "*$($c.PeerIP)*") {
    Write-Host ('OK: 已信任 ' + $c.PeerIP + '，可以远程执行了') -ForegroundColor Green
} else {
    Write-Host 'FAIL: 设置未生效' -ForegroundColor Red
}

# 顺手验证一次连通性
try {
    $sec = ConvertTo-SecureString $c.PeerPass -AsPlainText -Force
    $cred = New-Object System.Management.Automation.PSCredential($c.PeerUser, $sec)
    $test = Invoke-Command -ComputerName $c.PeerIP -Credential $cred -Authentication Negotiate -ErrorAction Stop -ScriptBlock {
        $env:COMPUTERNAME
    }
    Write-Host ('OK: 远程执行已验证，远端主机名 = ' + $test) -ForegroundColor Green
} catch {
    Write-Host ('远程执行测试失败: ' + $_.Exception.Message) -ForegroundColor Yellow
}

Stop-Transcript | Out-Null
Start-Sleep -Seconds 3
