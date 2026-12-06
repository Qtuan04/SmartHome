$ErrorActionPreference='Stop'
& (Join-Path $PSScriptRoot 'restart-service.ps1') -StopOnly
Unregister-ScheduledTask -TaskName 'IotHome-BackgroundBridge' -Confirm:$false -ErrorAction SilentlyContinue
Write-Host 'Đã gỡ tự khởi động. Dữ liệu hàng đợi trong backend/data được giữ nguyên.'

