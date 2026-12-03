# ============================================================
#  在 E500 上运行 —— 必须以【管理员身份】打开 PowerShell
#  作用：建 trae 账户 + 启用 OpenSSH + 写入公钥 + 建双向共享目录
# ============================================================

$ErrorActionPreference = 'Continue'

# ---- 提权自检：没提权就直接退出，避免一堆“拒绝访问” ----
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host ""
    Write-Host "  ✗ 当前 PowerShell 不是管理员，脚本无法继续。" -ForegroundColor Red
    Write-Host "    请按 Win+X 选「终端(管理员)」，或搜索 PowerShell 右键「以管理员身份运行」，" -ForegroundColor Yellow
    Write-Host "    标题栏出现「管理员:」字样后再跑一次。" -ForegroundColor Yellow
    Write-Host ""
    return
}
Write-Host "  ✓ 已提权，开始执行" -ForegroundColor Green

$user = 'trae'
$pass = 'Trae@E500-2026'
$pub  = 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBUujUtSSwABQiiJ7TZq9FBb5fLaKeN3pyxYH5q5XeIF trae@laptop-e500'

Write-Host "[1/5] 创建本地账户 $user ..." -ForegroundColor Cyan
if (Get-LocalUser -Name $user -ErrorAction SilentlyContinue) {
    Set-LocalUser -Name $user -Password (ConvertTo-SecureString $pass -AsPlainText -Force)
    Write-Host "    账户已存在，已重置密码"
} else {
    New-LocalUser -Name $user -Password (ConvertTo-SecureString $pass -AsPlainText -Force) `
        -PasswordNeverExpires -Description 'Trae remote access' | Out-Null
    Write-Host "    已新建账户"
}
Add-LocalGroupMember -Group 'Administrators' -Member $user -ErrorAction SilentlyContinue
Write-Host "    已加入 Administrators 组"

Write-Host "[2/5] 安装并启动 OpenSSH Server ..." -ForegroundColor Cyan
$cap = Get-WindowsCapability -Online -Name 'OpenSSH.Server*'
if ($cap.State -ne 'Installed') {
    Add-WindowsCapability -Online -Name 'OpenSSH.Server~~~~0.0.1.0' | Out-Null
    Write-Host "    已安装 OpenSSH Server"
} else {
    Write-Host "    已安装过，跳过"
}
Set-Service -Name sshd -StartupType Automatic
Start-Service sshd
New-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -DisplayName 'OpenSSH Server (sshd)' `
    -Enabled True -Direction Inbound -Protocol TCP -Action Allow -LocalPort 22 `
    -ErrorAction SilentlyContinue | Out-Null
Write-Host "    服务已启动，防火墙已放行 22"

Write-Host "[3/5] 建立共享目录（双向工作区）..." -ForegroundColor Cyan
$vol = Get-Volume | Where-Object { $_.DriveLetter -and $_.DriveType -eq 'Fixed' } |
       Sort-Object SizeRemaining -Descending | Select-Object -First 1
$shareRoot = "$($vol.DriveLetter):\e500-share"
New-Item -ItemType Directory -Force -Path $shareRoot | Out-Null
if (Get-SmbShare -Name 'e500' -ErrorAction SilentlyContinue) {
    Remove-SmbShare -Name 'e500' -Force
}
New-SmbShare -Name 'e500' -Path $shareRoot -FullAccess $user | Out-Null
icacls $shareRoot /grant "${user}:(OI)(CI)F" | Out-Null
Write-Host "    $shareRoot  =  \\$env:COMPUTERNAME\e500"

Write-Host "[4/5] 写入公钥 ..." -ForegroundColor Cyan
$ak = "$env:ProgramData\ssh\administrators_authorized_keys"
Add-Content -Path $ak -Value $pub -Encoding ascii
icacls $ak /inheritance:r /grant 'Administrators:F' /grant 'SYSTEM:F' | Out-Null
New-Item -ItemType Directory -Force -Path "C:\Users\$user\.ssh" | Out-Null
Add-Content -Path "C:\Users\$user\.ssh\authorized_keys" -Value $pub -Encoding ascii
Restart-Service sshd
Write-Host "    公钥已写入并重启 sshd"

Write-Host "[5/5] 本机信息 ..." -ForegroundColor Cyan
Write-Host "---- 以下内容请回传给我 ----"
Write-Host "HOSTNAME : $env:COMPUTERNAME"
Write-Host "OS       : $((Get-CimInstance Win32_OperatingSystem).Caption)"
Write-Host "CPU      : $((Get-CimInstance Win32_Processor)[0].Name)"
Write-Host "CORES    : $((Get-CimInstance Win32_Processor | Measure-Object NumberOfCores -Sum).Sum)"
Write-Host "RAM_GB   : $([math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory/1GB,1))"
Write-Host "SSHD     : $((Get-Service sshd).Status)"
Write-Host "SHARE    : $shareRoot"
Write-Host "IP       : $((Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -like '192.168.*' } | Select-Object -First 1).IPAddress)"
Write-Host "---- 磁盘 ----"
Get-Volume | Where-Object { $_.DriveLetter } | ForEach-Object {
    Write-Host ("  {0}: {1}  剩余 {2} GB / 共 {3} GB" -f $_.DriveLetter, $_.FileSystemLabel,
        [math]::Round($_.SizeRemaining/1GB,1), [math]::Round($_.Size/1GB,1))
}
Write-Host "---- 共享 ----"
Get-SmbShare | ForEach-Object { Write-Host ("  {0} -> {1}" -f $_.Name, $_.Path) }
Write-Host "---- 已装运行时 ----"
foreach ($c in 'node','npm','python','py','git') {
    $x = Get-Command $c -ErrorAction SilentlyContinue
    if ($x) { Write-Host ("  {0}: {1}" -f $c, $x.Source) } else { Write-Host ("  {0}: 未安装" -f $c) }
}
Write-Host "============ 完成 ============"
