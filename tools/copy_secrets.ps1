# GitHub の Secrets に貼る値を、1つずつクリップボードにコピーする補助スクリプト。
# 値は画面に表示しません。
# 使い方: PowerShell で  .\tools\copy_secrets.ps1

$dir = Join-Path $PSScriptRoot "..\.secrets\github-secrets"
$names = @("ASC_KEY_P8", "DEV_CERT_P12", "DEV_CERT_PASSWORD", "INSTALL_PATH_TOKEN", "APPLE_TEAM_ID", "ASC_KEY_ID", "ASC_ISSUER_ID", "INSTALL_DOMAIN", "VERCEL_ORG_ID", "VERCEL_PROJECT_ID")

Write-Host ""
Write-Host "GitHub の画面: https://github.com/hannaue/WanLock-app/settings/secrets/actions/new"
Write-Host "1つずつ、Name に名前を入れ、Secret の欄で Ctrl+V を押して「Add secret」を押してください。"
Write-Host ""

$i = 1
foreach ($n in $names) {
    $file = Join-Path $dir "$n.txt"
    if (-not (Test-Path $file)) { Write-Host "[$i/11] $n のファイルがありません: $file"; $i++; continue }
    Get-Content $file -Raw | Set-Clipboard
    Write-Host "[$i/11] Name: $n   (値をコピーしました。GitHub で Ctrl+V)"
    Read-Host "     貼り終わったら Enter"
    $i++
}

Set-Clipboard -Value " "
Write-Host "[11/11] Name: VERCEL_TOKEN   (Vercel で作ったトークンを貼ってください)"
Write-Host ""
Write-Host "終わりです。クリップボードは空にしました。"
