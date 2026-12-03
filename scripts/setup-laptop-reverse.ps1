# ============================================================
#  在【本机 DELIGHT】上运行 —— 需要管理员权限
#  作用：让 E500 访问本机 C: / D:，并做安全加固
#
#  共享：
#   - laptop-c  -> C:\  读写
#   - laptop-d  -> D:\  读写
#  账户：e500（标准用户），随机强密码
#  加固：
#   - SMB 入站仅 445，且只允许 E500 的 IP
#   - 关闭不安全来宾登录、开启 SMB 签名、关闭 SMB1
#   - 账户锁定 5 次 / 15 分钟
#   - 禁用 Guest
# ============================================================

$ErrorActionPreference = 'Continue'
Start-Transcript -Path 'd:\Trae\_laptop_reverse.log' -Force | Out-Null

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host "!! 未提权，中止" -ForegroundColor Red
    Stop-Transcript | Out-Null
    return
}
Write-Host "OK 已提权" -ForegroundColor Green

$user = 'e500'
$peer = '192.168.18.203'   # E500 的 IP

# 生成 20 位随机强密码
function New-StrongPassword {
    $chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#$%&*'
    -join (1..20 | ForEach-Object { $chars[(Get-Random -Maximum $chars.Length)] })
}
$pass = New-StrongPassword

Write-Host "[1/6] 创建本机账户 $user ..." -ForegroundColor Cyan
if (Get-LocalUser -Name $user -ErrorAction SilentlyContinue) {
    Set-LocalUser -Name $user -Password (ConvertTo-SecureString $pass -AsPlainText -Force)
    Write-Host "    账户已存在，已重置为随机密码"
} else {
    New-LocalUser -Name $user -Password (ConvertTo-SecureString $pass -AsPlainText -Force) `
        -PasswordNeverExpires -Description 'E500 remote access' | Out-Null
    Write-Host "    已新建账户"
}
Write-Host "    类型：标准用户（非管理员）"

Write-Host "[2/6] 建立共享 laptop-c / laptop-d ..." -ForegroundColor Cyan
foreach ($s in @(@{N='laptop-c'; P='C:\'}, @{N='laptop-d'; P='D:\'})) {
    if (Get-SmbShare -Name $s.N -ErrorAction SilentlyContinue) {
        Remove-SmbShare -Name $s.N -Force
    }
    New-SmbShare -Name $s.N -Path $s.P -FullAccess $user -ErrorAction SilentlyContinue | Out-Null
    Write-Host ("    {0}  ->  {1}" -f $s.N, $s.P)
}

Write-Host "[3/6] 设置 NTFS 权限（读写）..." -ForegroundColor Cyan
& icacls 'C:\' /grant "${user}:(OI)(CI)M" | Out-Null
Write-Host "    C:\ 授予 修改"
& icacls 'D:\' /grant "${user}:(OI)(CI)M" | Out-Null
Write-Host "    D:\ 授予 修改"

Write-Host "[4/6] 防火墙：SMB 仅允许 E500 ..." -ForegroundColor Cyan
# 先关掉系统自带的、对所有地址开放的 SMB 入站规则
Get-NetFirewallRule -DisplayGroup "文件和打印机共享" -ErrorAction SilentlyContinue |
    Where-Object { $_.Direction -eq 'Inbound' -and $_.DisplayName -like '*SMB-In*' } |
    Disable-NetFirewallRule -ErrorAction SilentlyContinue
# 只开 445，且只放行 E500 这一个 IP
if (Get-NetFirewallRule -Name 'Trae-SMB-In' -ErrorAction SilentlyContinue) {
    Remove-NetFirewallRule -Name 'Trae-SMB-In'
}
New-NetFirewallRule -Name 'Trae-SMB-In' -DisplayName 'Trae SMB In (E500 only)' `
    -Enabled True -Direction Inbound -Protocol TCP -Action Allow `
    -LocalPort 445 -RemoteAddress $peer | Out-Null
Write-Host "    445 仅放行 $peer"

Write-Host "[5/6] 安全加固 ..." -ForegroundColor Cyan
Set-SmbClientConfiguration -EnableInsecureGuestLogons $false -RequireSecuritySignature $true -Force -ErrorAction SilentlyContinue
Write-Host "    已关闭不安全来宾登录，已开启 SMB 客户端签名"
Set-SmbServerConfiguration -EnableSMB1Protocol $false -RequireSecuritySignature $true -Force -ErrorAction SilentlyContinue
Write-Host "    已关闭 SMB1，已开启 SMB 服务端签名"
Disable-LocalUser -Name 'Guest' -ErrorAction SilentlyContinue
Write-Host "    已禁用 Guest"
net accounts /lockoutthreshold:5 /lockoutduration:15 /lockoutwindow:15 | Out-Null
Write-Host "    账户锁定：5 次失败锁 15 分钟"

Write-Host "[6/6] 结果 ..." -ForegroundColor Cyan
$ip = (Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -like '192.168.*' } | Select-Object -First 1).IPAddress
Write-Host ""
Write-Host "============ 请抄下这段 ============" -ForegroundColor Yellow
Write-Host "LAPTOP   : $env:COMPUTERNAME"
Write-Host "IP       : $ip"
Write-Host "USER     : $user"
Write-Host "PASS     : $pass"
Write-Host ("C_SHARE  : \\{0}\laptop-c  (读写)" -f $ip)
Write-Host ("D_SHARE  : \\{0}\laptop-d  (读写)" -f $ip)
Write-Host "====================================" -ForegroundColor Yellow
Write-Host ""
Write-Host "注意：C:\ 已授予修改权限，可写系统目录，请勿把此账户密码外传。" -ForegroundColor DarkYellow

Stop-Transcript | Out-Null
