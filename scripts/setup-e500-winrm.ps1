$ErrorActionPreference = 'Continue'
$log = 'D:\e500-share\setup.log'
Start-Transcript -Path $log -Force | Out-Null

Write-Output '=== STEP1 enable WinRM ==='
try {
    Enable-PSRemoting -Force -SkipNetworkProfileCheck -ErrorAction Stop
    Write-Output 'WinRM enabled OK'
} catch {
    Write-Output ('WinRM enable failed: ' + $_.Exception.Message)
}
Write-Output ('WinRM service: ' + (Get-Service WinRM -ErrorAction SilentlyContinue).Status)

Write-Output '=== STEP2 restrict WinRM firewall ==='
Get-NetFirewallRule -Name 'WINRM-HTTP-In-TCP*' -ErrorAction SilentlyContinue |
    Set-NetFirewallRule -RemoteAddress 192.168.18.111 -ErrorAction SilentlyContinue
Get-NetFirewallRule -Name 'WINRM-HTTP-In-TCP*' -ErrorAction SilentlyContinue |
    ForEach-Object { Write-Output ('  ' + $_.Name + ' -> ' + $_.Enabled + ' / ' + ($_.RemoteAddress -join ',')) }

Write-Output '=== STEP3 try OpenSSH again (capture error) ==='
try {
    $cap = Get-WindowsCapability -Online -Name 'OpenSSH.Server*'
    Write-Output ('  capability state: ' + $cap.State)
    if ($cap.State -ne 'Installed') {
        $r = Add-WindowsCapability -Online -Name 'OpenSSH.Server~~~~0.0.1.0' -ErrorAction Stop
        Write-Output ('  install result: ' + $r.RestartNeeded)
    }
} catch {
    Write-Output ('  OpenSSH install failed: ' + $_.Exception.Message)
    Write-Output ('  HRESULT: ' + ('0x{0:X8}' -f $_.Exception.HResult))
}
Write-Output ('  sshd: ' + (Get-Service sshd -ErrorAction SilentlyContinue).Status)

Write-Output '=== STEP4 system info ==='
Write-Output ('  host: ' + $env:COMPUTERNAME)
Write-Output ('  user: ' + [Environment]::UserName)
Write-Output '=== DONE ==='

Stop-Transcript | Out-Null
