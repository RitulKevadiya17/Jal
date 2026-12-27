# Saves the Google map key for the phone app into mobile/android/local.properties
# (that file is not uploaded to GitHub). The key is typed hidden and never printed.
$s = Read-Host -AsSecureString 'Paste the Google map key, then press Enter'
$k = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)).Trim()
if ($k.Length -lt 30) { Write-Host 'Key looks too short, nothing saved.'; exit 1 }
$f = Join-Path $PSScriptRoot 'mobile/android/local.properties'
$lines = @()
if (Test-Path $f) { $lines = @(Get-Content $f | Where-Object { -not $_.StartsWith('MAPS_API_KEY=') }) }
$lines += ('MAPS_API_KEY=' + $k)
Set-Content -Path $f -Value $lines -Encoding ascii
Write-Host ('MAP KEY SAVED OK, length ' + $k.Length)
