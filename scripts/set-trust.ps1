Start-Transcript -Path 'd:\Trae\e500-link\logs\trust.log' -Force | Out-Null
Set-Item WSMan:\localhost\Client\TrustedHosts 192.168.18.203 -Force
$v = (Get-Item WSMan:\localhost\Client\TrustedHosts).Value
Write-Host ('TrustedHosts = ' + $v)
if ($v -eq '192.168.18.203') {
    Write-Host 'OK: WinRM trust set. Ready to connect to E500.' -ForegroundColor Green
} else {
    Write-Host 'FAIL: setting not applied.' -ForegroundColor Red
}
Stop-Transcript | Out-Null
Start-Sleep -Seconds 3
