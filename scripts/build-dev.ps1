<#
  Builds the menu app for its DEV project (cafe-countryside-menu-dev) into build/web-dev.
  Orders from this build go to DEV billing (why-not-cafe-dev). It only builds; deploy with:
    cd cafe_countryside_menu
    firebase deploy --config firebase.dev.json --only hosting --project cafe-countryside-menu-dev
  Never use --config firebase.dev.json with the live project.
#>
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$app = Join-Path $root 'cafe_countryside_menu'
$commit = (git -C $root rev-parse --short HEAD).Trim()
$dirty = (git -C $root status --porcelain -- cafe_countryside_menu) | Where-Object { $_ -and $_ -notmatch '\.firebase/' }
$wip = if ($dirty) { '+wip' } else { '' }
$buildId = "$commit$wip-dev@$((Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm'))"
Write-Host "Building DEV BUILD_ID=$buildId"
Push-Location $app
try {
  flutter build web --release --no-wasm-dry-run --dart-define=MENU_DEV=true "--dart-define=BUILD_ID=$buildId" --output build/web-dev
  if ($LASTEXITCODE -ne 0) { throw "flutter build failed ($LASTEXITCODE)" }
} finally { Pop-Location }
Write-Host 'Done. Not deployed.'
