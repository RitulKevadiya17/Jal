# Runs the app on the USB phone, talking to the server on this laptop (localhost:8080).
$sdk = $env:ANDROID_HOME
if (-not $sdk) { $sdk = Join-Path $env:LOCALAPPDATA 'Android\Sdk' }
$adb = Join-Path $sdk 'platform-tools\adb.exe'
if (-not (Test-Path $adb)) { $c = Get-Command adb -ErrorAction SilentlyContinue; if ($c) { $adb = $c.Source } }
Write-Host "adb: $adb"
& $adb devices
& $adb reverse tcp:8080 tcp:8080
Write-Host "reverse set: $LASTEXITCODE"
flutter run --release --dart-define=API_URL=http://localhost:8080
