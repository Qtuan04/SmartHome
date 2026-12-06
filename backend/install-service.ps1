$ErrorActionPreference='Stop'
$serviceScript=Join-Path $PSScriptRoot 'run-service.ps1'
if(-not(Test-Path -LiteralPath $serviceScript)){throw 'Không tìm thấy run-service.ps1'}
$launcher=Join-Path $PSScriptRoot 'run-service.vbs'
if(-not(Test-Path -LiteralPath $launcher)){throw 'Không tìm thấy run-service.vbs'}
$action=New-ScheduledTaskAction -Execute (Join-Path $env:SystemRoot 'System32\wscript.exe') -Argument ('//B "'+$launcher+'"') -WorkingDirectory $PSScriptRoot
$trigger=New-ScheduledTaskTrigger -AtLogOn -User ([Security.Principal.WindowsIdentity]::GetCurrent().Name)
$watchdog=New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 1)
$settings=New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
$principal=New-ScheduledTaskPrincipal -UserId ([Security.Principal.WindowsIdentity]::GetCurrent().Name) -LogonType Interactive -RunLevel Limited
Register-ScheduledTask -TaskName 'IotHome-BackgroundBridge' -Action $action -Trigger @($trigger,$watchdog) -Settings $settings -Principal $principal -Description 'Nhận MQTT, lưu Supabase, gửi Telegram và phục vụ AI Nhà Tuấn.' -Force | Out-Null
Start-ScheduledTask -TaskName 'IotHome-BackgroundBridge'
Write-Host 'Đã cài bộ thu nền tự chạy khi đăng nhập Windows. Log: backend/data/service.log'
