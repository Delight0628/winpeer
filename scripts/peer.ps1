# ============================================================
#  WinPeer 日常使用（不需要管理员）
#
#  .\peer.ps1 -Map                     把远端所有磁盘映射成本地盘符
#  .\peer.ps1 -Command "node -v"       在远端执行命令，用它的 CPU
#  .\peer.ps1 -Info                    查看远端硬件信息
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

function Get-PeerCredential {
    $sec = ConvertTo-SecureString $c.PeerPass -AsPlainText -Force
    return New-Object System.Management.Automation.PSCredential($c.PeerUser, $sec)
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
    $cred = Get-PeerCredential
    Invoke-Command -ComputerName $c.PeerIP -Credential $cred -Authentication Negotiate `
        -ScriptBlock ([scriptblock]::Create($Command))
}

if ($Info) {
    $cred = Get-PeerCredential
    Invoke-Command -ComputerName $c.PeerIP -Credential $cred -Authentication Negotiate -ScriptBlock {
        [PSCustomObject]@{
            Host      = $env:COMPUTERNAME
            OS        = (Get-CimInstance Win32_OperatingSystem).Caption
            CPU       = (Get-CimInstance Win32_Processor)[0].Name
            Cores     = (Get-CimInstance Win32_Processor | Measure-Object NumberOfCores -Sum).Sum
            RAM_GB    = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 1)
            WinRM     = (Get-Service WinRM).Status
        }
    } | Format-List
}

if (-not $Map -and -not $Command -and -not $Info) {
    Write-Host '用法:'
    Write-Host '  .\peer.ps1 -Map                    映射远端磁盘'
    Write-Host '  .\peer.ps1 -Command "node -v"      在远端执行命令'
    Write-Host '  .\peer.ps1 -Info                   查看远端硬件信息'
}
