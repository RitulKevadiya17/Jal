# Commits everything in this JalLink folder and pushes it to GitHub (RitulKevadiya17/Jal, branch main).
# The commit message is the first line of commit-message.txt.
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
$remote = "https://github.com/RitulKevadiya17/Jal.git"
if (-not (Test-Path "commit-message.txt")) { Write-Host "Write the commit message in commit-message.txt first."; exit 1 }
$msg = (Get-Content "commit-message.txt" -TotalCount 1).Trim()
if (-not $msg) { Write-Host "commit-message.txt is empty."; exit 1 }
if (-not (Test-Path ".git")) { git init -b main | Out-Null }
if (-not (git config user.email)) {
  git config user.name  "Ritul Kevadiya"
  git config user.email "RitulKevadiya17@users.noreply.github.com"
}
git add -A
git commit -m $msg 2>$null
if ($LASTEXITCODE -ne 0) { Write-Host "(nothing new to commit)" }
$ErrorActionPreference = "Continue"
if (-not (git remote 2>$null | Select-String -Quiet "^origin$")) { git remote add origin $remote }
git branch -M main
git push -u origin main
Write-Host ""
Write-Host "Done. Files in the repository:" (git ls-files | Measure-Object).Count
git log --oneline -1
