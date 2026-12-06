param([switch]$StopOnly)
$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
if($StopOnly){Disable-ScheduledTask -TaskName IotHome-BackgroundBridge | Out-Null}
Stop-ScheduledTask -TaskName IotHome-BackgroundBridge -ErrorAction SilentlyContinue
$listener=Get-NetTCPConnection -LocalPort 8787 -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
if($listener){
  $processInfo=Get-CimInstance Win32_Process -Filter "ProcessId=$($listener.OwningProcess)"
  $expected=[IO.Path]::GetFullPath((Join-Path $root '.tools/node/node.exe'))
  if($processInfo.ExecutablePath -eq $expected -and $processInfo.CommandLine -match 'bootstrap\.mjs'){
    Stop-Process -Id $processInfo.ProcessId
  }else{throw 'Cổng 8787 thuộc tiến trình chưa xác minh; không tự dừng tiến trình này.'}
}
if(-not $StopOnly){
  Enable-ScheduledTask -TaskName IotHome-BackgroundBridge | Out-Null
  Start-ScheduledTask -TaskName IotHome-BackgroundBridge
  $ready=$false
  for($attempt=0;$attempt -lt 15;$attempt++){
    try{$health=Invoke-RestMethod 'http://127.0.0.1:8787/health' -TimeoutSec 1;if($health.provider -eq 'gemini'){$ready=$true;break}}catch{}
    Start-Sleep -Seconds 1
  }
  if(-not $ready){throw 'Bộ thu chưa sẵn sàng. Kiểm tra backend/data/service.log.'}
  Write-Host 'Đã khởi động lại bộ thu nền và AI.'
}
else{Write-Host 'Đã dừng bộ thu nền và AI.'}
