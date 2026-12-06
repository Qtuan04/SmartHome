$ErrorActionPreference='Stop'
$projectRoot=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$sdkLine=Get-Content (Join-Path $projectRoot 'android/local.properties') | Where-Object {$_ -match '^sdk.dir='} | Select-Object -First 1
if(-not $sdkLine){throw 'Không tìm thấy sdk.dir trong android/local.properties.'}
$sdkDirectory=$sdkLine.Substring(8).Replace('\\','\').Replace('\:',':')
$adbPath=Join-Path $sdkDirectory 'platform-tools/adb.exe'
if(-not(Test-Path -LiteralPath $adbPath)){throw 'Không tìm thấy adb.exe trong Android SDK.'}
$emulators=@(& $adbPath devices | Where-Object {$_ -match '^(emulator-\d+)\s+device\s*$'} | ForEach-Object {($_ -split '\s+')[0]})
if($emulators.Count -eq 0){throw 'Mở giả lập Android rồi chạy lại.'}
& (Join-Path $PSScriptRoot 'restart-service.ps1')
foreach($serial in $emulators){
  & $adbPath -s $serial reverse tcp:8787 tcp:8787
  if($LASTEXITCODE -ne 0){throw 'Không nối được cổng backend vào giả lập.'}
  Write-Host "Đã nối backend cho $serial. Mở app và bấm tải lại."
}
