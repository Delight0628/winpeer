# ============================================================
#  WinPeer 一键体检 —— 一眼看出哪一环断了
#    .\status.ps1
#  每项输出 OK / FAIL / WARN，最后给出建议
# ============================================================
$ErrorActionPreference = 'SilentlyContinue'
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'config.ps1')
$c = $Config

$results = @()
function Add-Row($name, $state, $detail) {
    $script:results += [pscustomobject]@{ 检查 = $name; 状态 = $state; 详情 = $detail }
}

# 1 Tailscale 程序
$tsExe = 'C:\Program Files\Tailscale\tailscale.exe'
if (Test-Path $tsExe) { Add-Row 'Tailscale 程序' 'OK' '已安装' }
else { Add-Row 'Tailscale 程序' 'FAIL' '未安装' }

# 2 Tailscale 服务
$svc = Get-Service Tailscale
if ($svc -and $svc.Status -eq 'Running') { Add-Row 'Tailscale 服务' 'OK' 'Running' }
else { Add-Row 'Tailscale 服务' 'FAIL' $(if ($svc) { $svc.Status } else { '不存在' }) }

# 3 Tailscale 登录态与对端
$selfIp = ''
if (Test-Path $tsExe) {
    $selfIp = (& $tsExe ip -4 2>$null | Select-Object -First 1)
    $st = (& $tsExe status 2>$null) -join "`n"
    if ($st -match 'Logged out') { Add-Row 'Tailscale 登录' 'FAIL' '未登录，需 tailscale up' }
    elseif ($selfIp) { Add-Row 'Tailscale 登录' 'OK' ('本机 ' + $selfIp) }
    else { Add-Row 'Tailscale 登录' 'WARN' '状态未知' }

    if ($st -match [regex]::Escape($c.PeerName)) { Add-Row '对端在线' 'OK' $c.PeerName }
    else { Add-Row '对端在线' 'WARN' ($c.PeerName + ' 未出现在节点列表') }
}

# 4 TCP 445 可达性
$t = Test-NetConnection -ComputerName $c.PeerIP -Port 445 -WarningAction SilentlyContinue
if ($t.TcpTestSucceeded) { Add-Row 'TCP 445' 'OK' ($c.PeerIP + ':445 可达') }
else { Add-Row 'TCP 445' 'FAIL' ($c.PeerIP + ':445 不可达') }

# 5 盘符映射
foreach ($s in $c.PeerShares) {
    if (-not $s.Drive) { continue }
    $path = ('{0}:\' -f $s.Drive)
    if (Test-Path $path) {
        $drv = Get-PSDrive $s.Drive
        $target = (Get-CimInstance Win32_LogicalDisk -Filter ("DeviceID='{0}:'" -f $s.Drive)).ProviderName
        Add-Row ('盘符 ' + $s.Drive + ':') 'OK' $target
    } else {
        Add-Row ('盘符 ' + $s.Drive + ':') 'FAIL' '未映射'
    }
}

# 6 防火墙白名单
$fw = Get-NetFirewallRule -Name 'WinPeer-SMB-In'
if ($fw) {
    $af = $fw | Get-NetFirewallAddressFilter
    $list = ($af.RemoteAddress) -join ','
    if ($list -match [regex]::Escape($c.PeerIP)) { Add-Row '防火墙白名单' 'OK' $list }
    else { Add-Row '防火墙白名单' 'FAIL' ('未包含 ' + $c.PeerIP + '，当前: ' + $list) }
} else {
    Add-Row '防火墙白名单' 'WARN' '规则 WinPeer-SMB-In 不存在'
}

# 7 自愈任务
$task = Get-ScheduledTask -TaskName 'WinPeer-Persist'
if ($task) { Add-Row '自愈任务' 'OK' $task.State }
else { Add-Row '自愈任务' 'WARN' '未注册，跑 04-persist.ps1 -Install' }

$results | Format-Table -AutoSize

$bad = ($results | Where-Object { $_.状态 -eq 'FAIL' }).Count
Write-Host ''
if ($bad -eq 0) {
    Write-Host '全部正常。' -ForegroundColor Green
} else {
    Write-Host ('有 ' + $bad + ' 项失败，建议依次排查：') -ForegroundColor Yellow
    $results | Where-Object { $_.状态 -eq 'FAIL' } | ForEach-Object {
        Write-Host ('  - ' + $_.检查 + ': ' + $_.详情) -ForegroundColor Yellow
    }
    Write-Host ''
    Write-Host '常见修法:'
    Write-Host '  Tailscale 未登录   -> tailscale up'
    Write-Host '  445 不可达         -> 对端防火墙白名单未包含本机 IP'
    Write-Host '  盘符未映射         -> .\04-persist.ps1'
    Write-Host '  任务未注册         -> .\04-persist.ps1 -Install'
}
