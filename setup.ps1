# JalLink one-time setup for Windows.
# Run from the JalLink folder:  Right-click > "Run with PowerShell"
# or in PowerShell:  powershell -ExecutionPolicy Bypass -File .\setup.ps1

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$mobile = Join-Path $root "mobile"

function Step($t) { Write-Host "`n==> $t" -ForegroundColor Cyan }
function Have($cmd) { return [bool](Get-Command $cmd -ErrorAction SilentlyContinue) }

# ---------------------------------------------------------------- Git
Step "Checking Git"
if (-not (Have git)) {
  Write-Host "Installing Git with winget..."
  winget install --id Git.Git -e --accept-source-agreements --accept-package-agreements
  $env:Path = [Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [Environment]::GetEnvironmentVariable("Path","User")
}

# ---------------------------------------------------------------- Flutter
Step "Checking Flutter"
if (-not (Have flutter)) {
  $flutterHome = "C:\src\flutter"
  if (-not (Test-Path $flutterHome)) {
    Write-Host "Downloading Flutter (stable) to $flutterHome ... this takes a few minutes."
    New-Item -ItemType Directory -Force -Path "C:\src" | Out-Null
    git clone https://github.com/flutter/flutter.git -b stable --depth 1 $flutterHome
  }
  $bin = Join-Path $flutterHome "bin"
  $userPath = [Environment]::GetEnvironmentVariable("Path","User")
  if ($userPath -notlike "*$bin*") {
    [Environment]::SetEnvironmentVariable("Path", "$userPath;$bin", "User")
    Write-Host "Added $bin to your PATH (open a new terminal later to use 'flutter' anywhere)."
  }
  $env:Path += ";$bin"
}
flutter --version

# ---------------------------------------------------------------- Android
Step "Checking Android toolchain"
flutter doctor
Write-Host "`nIf Android licences are not accepted, answer 'y' to each prompt now:" -ForegroundColor Yellow
flutter doctor --android-licenses

# ---------------------------------------------------------------- Project
Step "Generating Android and iOS project files (keeps all JalLink code)"
Push-Location $mobile
flutter create --org in.jallink --project-name jallink --platforms android,ios .

# Release builds need INTERNET (fonts now, API later). Debug builds already have it.
$manifest = Join-Path $mobile "android\app\src\main\AndroidManifest.xml"
$xml = Get-Content $manifest -Raw
if ($xml -notmatch "android.permission.INTERNET") {
  $xml = $xml -replace "<application", "<uses-permission android:name=`"android.permission.INTERNET`"/>`r`n    <application"
}
$xml = $xml -replace 'android:label="jallink"', 'android:label="JalLink"'
Set-Content -Path $manifest -Value $xml -Encoding UTF8

Step "Installing packages"
flutter pub get

Step "Checking the code"
flutter analyze
flutter test
Pop-Location

Write-Host "`nDone." -ForegroundColor Green
Write-Host "Next: connect your Android phone (USB debugging on) or start an emulator, then run:"
Write-Host "  cd `"$mobile`"" -ForegroundColor White
Write-Host "  flutter run" -ForegroundColor White
