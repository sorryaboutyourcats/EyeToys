# Deploys the Steam Frame Eyes D1 database + Cloudflare Worker leaderboard.
# Run from PowerShell in the repo root or leaderboard/ folder:
#   powershell -ExecutionPolicy Bypass -File leaderboard/deploy.ps1

$ErrorActionPreference = "Stop"
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = Split-Path -Parent $dir
Set-Location $dir

function New-HexSecret([int]$bytes) {
    $buf = New-Object byte[] $bytes
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    $rng.GetBytes($buf)
    return ([System.BitConverter]::ToString($buf) -replace '-', '').ToLowerInvariant()
}

Write-Host "1. Checking Wrangler authentication..." -ForegroundColor Cyan
npx --yes wrangler whoami | Out-Null
if ($LASTEXITCODE -ne 0) {
    Write-Host "Not logged in cleanly - opening Wrangler login in browser..." -ForegroundColor Yellow
    npx --yes wrangler login
    if ($LASTEXITCODE -ne 0) { throw "wrangler login failed" }
}

Write-Host "2. Ensuring D1 database 'steamframeeyes-board' exists..." -ForegroundColor Cyan
$d1ListRaw = npx --yes wrangler d1 list --json
if ($LASTEXITCODE -ne 0) { throw "wrangler d1 list failed" }
$d1List = $d1ListRaw | ConvertFrom-Json
$db = $d1List | Where-Object { $_.name -eq "steamframeeyes-board" } | Select-Object -First 1
if (-not $db) {
    npx --yes wrangler d1 create steamframeeyes-board
    if ($LASTEXITCODE -ne 0) { throw "wrangler d1 create failed" }
    $d1ListRaw = npx --yes wrangler d1 list --json
    $d1List = $d1ListRaw | ConvertFrom-Json
    $db = $d1List | Where-Object { $_.name -eq "steamframeeyes-board" } | Select-Object -First 1
}
if (-not $db -or -not $db.uuid) { throw "Could not resolve D1 database UUID" }
$dbUuid = $db.uuid
Write-Host "   D1 UUID: $dbUuid" -ForegroundColor Green

$wranglerPath = Join-Path $dir "wrangler.jsonc"
$wranglerText = Get-Content $wranglerPath -Raw
$wranglerText = $wranglerText -replace '"database_id"\s*:\s*"[^"]+"', ('"database_id": "' + $dbUuid + '"')
Set-Content -Path $wranglerPath -Value $wranglerText -NoNewline

Write-Host "3. Applying schema.sql to remote D1..." -ForegroundColor Cyan
npx --yes wrangler d1 execute steamframeeyes-board --remote --file schema.sql
if ($LASTEXITCODE -ne 0) { throw "wrangler d1 execute failed" }

Write-Host "4. Deploying Cloudflare Worker..." -ForegroundColor Cyan
npx --yes wrangler deploy
if ($LASTEXITCODE -ne 0) { throw "wrangler deploy failed" }

Write-Host "5. Setting Worker secrets (CLIENT_KEY, IP_SALT, ADMIN_TOKEN)..." -ForegroundColor Cyan
$racerBoardPath = Join-Path $repoRoot "godot\scripts\racer\racer_board.gd"
$racerBoardText = Get-Content $racerBoardPath -Raw
if ($racerBoardText -notmatch 'const CLIENT_KEY := "([^"]+)"') {
    throw "Could not find CLIENT_KEY in godot/scripts/racer/racer_board.gd"
}
$clientKey = $Matches[1]
$ipSalt = New-HexSecret 24
$adminToken = New-HexSecret 32

$clientKey | npx --yes wrangler secret put CLIENT_KEY
if ($LASTEXITCODE -ne 0) { throw "Failed setting CLIENT_KEY secret" }
$ipSalt | npx --yes wrangler secret put IP_SALT
if ($LASTEXITCODE -ne 0) { throw "Failed setting IP_SALT secret" }
$adminToken | npx --yes wrangler secret put ADMIN_TOKEN
if ($LASTEXITCODE -ne 0) { throw "Failed setting ADMIN_TOKEN secret" }

Write-Host "6. Smoke-testing deployed endpoints..." -ForegroundColor Cyan
if ($racerBoardText -notmatch 'const API_URL := "([^"]+)"') {
    throw "Could not find API_URL in godot/scripts/racer/racer_board.gd"
}
$apiUrl = $Matches[1]
$health = Invoke-RestMethod -Uri "$apiUrl/health" -Method GET
$scores = Invoke-RestMethod -Uri "$apiUrl/scores?board=level1c" -Method GET
Write-Host ("   /health -> " + ($health | ConvertTo-Json -Compress)) -ForegroundColor Green
Write-Host ("   /scores?board=level1c -> " + ($scores | ConvertTo-Json -Compress)) -ForegroundColor Green

Write-Host "`nDone! Save this ADMIN_TOKEN in a password manager for moderation (it is NOT stored on disk):" -ForegroundColor Yellow
Write-Host "ADMIN_TOKEN=$adminToken" -ForegroundColor White
