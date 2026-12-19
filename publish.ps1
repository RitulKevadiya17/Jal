# Uploads ONLY this JalLink folder to GitHub (its own repository, separate from the user folder).
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
$remote = "https://github.com/RitulKevadiya17/Jal.git"
if (-not (Test-Path ".git")) { git init -b main | Out-Null }
if (-not (git config user.email)) {
  git config user.name  "Ritul Kevadiya"
  git config user.email "RitulKevadiya17@users.noreply.github.com"
}
git add -A
git commit -m "Plans v2: map pin address, circle zones with normal and upper-floor prices, plans + AutoPay + referral credit, leave-at-door photo, account deletion, new app screens" 2>$null
if ($LASTEXITCODE -ne 0) { Write-Host "(nothing new to commit)" }
$ErrorActionPreference = "Continue"
git remote remove origin 2>$null
git remote add origin $remote
git branch -M main
git push -u origin main
Write-Host ""
Write-Host "Done. Files in this commit:" (git ls-files | Measure-Object).Count
