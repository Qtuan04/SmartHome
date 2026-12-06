$ErrorActionPreference='Stop'
Set-Location -LiteralPath $PSScriptRoot
$nodeCommand=Get-Command node -ErrorAction SilentlyContinue
$portableNode=Join-Path $PSScriptRoot '../.tools/node/node.exe'
$nodePath=if(Test-Path -LiteralPath $portableNode){$portableNode}elseif($nodeCommand){$nodeCommand.Source}else{$portableNode}
if(-not(Test-Path -LiteralPath $nodePath)){throw 'Không tìm thấy Node.js. Cài Node.js 22 trở lên.'}
New-Item -ItemType Directory -Force -Path (Join-Path $PSScriptRoot 'data') | Out-Null
$logPath=Join-Path $PSScriptRoot 'data/service.log'
while($true){
  if((Test-Path -LiteralPath $logPath) -and (Get-Item -LiteralPath $logPath).Length -gt 10MB){
    Move-Item -LiteralPath $logPath -Destination ($logPath+'.previous') -Force
  }
  Add-Content -LiteralPath $logPath -Encoding Unicode -Value ('Starting service: '+(Get-Date).ToString('s'))
  try {
    # Windows PowerShell wraps native stderr as NativeCommandError when redirected.
    $ErrorActionPreference='Continue'
    & $nodePath bootstrap.mjs 2>&1 | ForEach-Object { $_.ToString() } |
      Out-File -LiteralPath $logPath -Encoding Unicode -Append -ErrorAction Stop
  } finally {
    $ErrorActionPreference='Stop'
  }
  Add-Content -LiteralPath $logPath -Encoding Unicode -Value ("Service exited with code $LASTEXITCODE")
  Start-Sleep -Seconds 5
}
