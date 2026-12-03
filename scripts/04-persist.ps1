# ============================================================
#  WinPeer 步骤 4 —— 开机自愈（重启后恢复全部状态）
#
#  在【两台机器上都跑一次】：
#    .\04-persist.ps1 -Install     注册自愈任务（本机注册为登录时，远端注册为开机时）
#    .\04-persist.ps1              手动跑一次自愈
#
#  原理：
#    共享、账户、WinRM 服务、防火墙规则本身就是持久化的，重启不会丢。
#    真正会失效的只有两件事，本脚本负责修补：
#      1) 盘符映射 —— 只在用户登录后才恢复，密码变了会失败
#      2) IP 白名单 —— DHCP 重新分址后对端 IP 变了就失效
#    脚本会先用主机名解析对端当前 IP，再据此修正，因此对 DHCP 有一定容错。
# ============================================================
param(
    [switch]$Install
)

$ErrorActionPreference = 'Continue'
$root = Split-Path $PSScriptRoot -Parent
$cfgPath = Join-Path $root 'config.ps1'
if (-not (Test-Path $cfgPath)) { Write-Host '缺少 config.ps1' -ForegroundColor Red; return }
. $cfgPath
$c = $Config

$isPeer = ($env:COMPUTERNAME -eq $c.PeerName)
$roleText = if ($isPeer) { '远端(peer)' } else { '本机(local)' }
$remoteName = if ($isPeer) { $c.LocalName } else { $c.PeerName }
$remoteIP = if ($isPeer) { $c.LocalIP } else { $c.PeerIP }

Write-Host ('角色: ' + $roleText + '  主机: ' + $env:COMPUTERNAME) -ForegroundColor Cyan

# ---------- 解析对端当前 IP ----------
try {
    $r = Resolve-DnsName -Name $remoteName -Type A -ErrorAction Stop |
         Where-Object { $_.IPAddress } | Select-Object -First 1
    if ($r) { $remoteIP = $r.IPAddress }
} catch { }
Write-Host ('对端 ' + $remoteName + ' 当前 IP: ' + $remoteIP)

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if ($isPeer) {
    # ---------- 远端：确保共享与 WinRM ----------
    Write-Host '[1] 检查共享与 WinRM' -ForegroundColor Cyan
    foreach ($s in $c.PeerShares) {
        if (-not (Get-SmbShare -Name $s.Name -ErrorAction SilentlyContinue)) {
            if ($isAdmin) {
                New-SmbShare -Name $s.Name -Path $s.Path -FullAccess $c.PeerUser -ErrorAction SilentlyContinue | Out-Null
                Write-Host ('    已补建共享 ' + $s.Name)
            } else {
                Write-Host ('    缺少共享 ' + $s.Name + '（需管理员补建）') -ForegroundColor Yellow
            }
        }
    }
    if ((Get-Service WinRM -ErrorAction SilentlyContinue).Status -ne 'Running') {
        try { Start-Service WinRM -ErrorAction Stop; Write-Host '    已启动 WinRM' } catch { }
    }
    Write-Host '    共享与 WinRM 检查完成'
} else {
    # ---------- 本机：重映射盘符 ----------
    Write-Host '[1] 等待网络就绪并重映射盘符' -ForegroundColor Cyan
    # 等待对端 445 就绪，最多 2 分钟（应对 Tailscale 未连上就触发的场景）
    $ready = $false
    for ($i = 1; $i -le 30; $i++) {
        if (Test-NetConnection -ComputerName $remoteIP -Port 445 -WarningAction SilentlyContinue -InformationLevel Quiet) {
            $ready = $true; break
        }
        Start-Sleep -Seconds 4
    }
    if ($ready) { Write-Host ('    对端 445 就绪（第 ' + $i + ' 次探测）') }
    else { Write-Host '    对端 445 未就绪，仍尝试映射' -ForegroundColor Yellow }

    foreach ($s in $c.PeerShares) {
        if (-not $s.Drive) { continue }
        $unc = '\\{0}\{1}' -f $remoteIP, $s.Name
        $lp = ('{0}:\' -f $s.Drive)
        if (Test-Path $lp) { Write-Host ('    {0}: 已存在' -f $s.Drive); continue }
        $delays = @(2, 5, 10, 20, 30)
        $ok = $false
        for ($k = 0; $k -lt $delays.Count; $k++) {
            & net use ('{0}:' -f $s.Drive) /delete /y 2>$null | Out-Null
            & net use ('{0}:' -f $s.Drive) $unc /user:$($c.PeerUser) $c.PeerPass /persistent:yes 2>$null | Out-Null
            if (Test-Path $lp) { $ok = $true; break }
            Start-Sleep -Seconds $delays[$k]
        }
        if ($ok) {
            Write-Host ('    {0}: -> {1}  OK' -f $s.Drive, $unc) -ForegroundColor Green
        } else {
            Write-Host ('    {0}: -> {1}  FAIL（已重试 {2} 次）' -f $s.Drive, $unc, $delays.Count) -ForegroundColor Red
        }
    }
}

# ---------- 2. 修正防火墙白名单 ----------
Write-Host '[2] 修正防火墙白名单' -ForegroundColor Cyan
if (-not $isAdmin) {
    Write-Host '    跳过：需要管理员权限' -ForegroundColor Yellow
} else {
    if (Get-NetFirewallRule -Name 'WinPeer-SMB-In' -ErrorAction SilentlyContinue) {
        Set-NetFirewallRule -Name 'WinPeer-SMB-In' -RemoteAddress $remoteIP -ErrorAction SilentlyContinue
        Write-Host ('    SMB 445 仅放行 ' + $remoteIP)
    } else {
        Write-Host '    规则不存在，跳过'
    }
}

# ---------- 3. 注册自愈任务 ----------
if ($Install) {
    Write-Host '[3] 注册自愈任务' -ForegroundColor Cyan
    $taskName = 'WinPeer-Persist'
    $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $argLine = '-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + (Join-Path $PSScriptRoot '04-persist.ps1') + '"'
    $action = New-ScheduledTaskAction -Execute $psExe -Argument $argLine
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
        -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 5) -ExecutionTimeLimit (New-TimeSpan -Minutes 30)
    if ($isPeer) {
        $trigger = New-ScheduledTaskTrigger -AtStartup
        $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    } else {
        $trigger = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
        $principal = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive -RunLevel Limited
    }
    try {
        Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger `
            -Settings $settings -Principal $principal -Force -ErrorAction Stop | Out-Null
        Write-Host ('    已注册: ' + $taskName) -ForegroundColor Green
    } catch {
        Write-Host ('    注册失败: ' + $_.Exception.Message) -ForegroundColor Red
        Write-Host '    需要管理员权限，请以管理员身份重跑 -Install'
    }
}

Write-Host ''
Write-Host '完成。' -ForegroundColor Green
