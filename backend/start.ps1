$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot
if (-not (Test-Path -LiteralPath '.env')) {
  Copy-Item -LiteralPath '.env.example' -Destination '.env'
  Write-Host 'Đã tạo backend/.env. Cấu hình MQTT và Supabase rồi chạy lại. Không gửi khóa qua chat.'
  exit 0
}
$nodeCommand = Get-Command node -ErrorAction SilentlyContinue

$portableNode = Join-Path $PSScriptRoot '../.tools/node/node.exe'
if (Test-Path -LiteralPath $portableNode) { & $portableNode bootstrap.mjs; exit $LASTEXITCODE }
if ($nodeCommand) { & $nodeCommand.Source bootstrap.mjs; exit $LASTEXITCODE }
throw 'Cài Node.js 22 trở lên rồi chạy lại file này.'

