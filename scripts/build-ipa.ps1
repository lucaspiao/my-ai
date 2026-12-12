# 自动：建仓库 -> 推送 -> 触发 macOS 构建 -> 下载 unsigned .ipa 到桌面
# 前提：已运行 gh auth login 完成登录
$ErrorActionPreference = 'Stop'
$git = 'C:\Program Files\Git\cmd\git.exe'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
Set-Location $root

gh auth status 2>$null | Out-Null
if ($LASTEXITCODE -ne 0) { Write-Host '未登录 GitHub，请先运行: gh auth login'; exit 1 }

$login = (gh api user --jq .login)
Write-Host "GitHub 用户: $login"

$repo = 'my-ai'
$exists = $false
gh repo view "$login/$repo" 2>$null | Out-Null
if ($LASTEXITCODE -eq 0) { $exists = $true }

if (-not (Test-Path (Join-Path $root '.git'))) {
    & $git init -b main | Out-Null
}
& $git add -A
& $git -c user.email="ai@local" -c user.name="ai" commit -m "init" 2>$null | Out-Null

if (-not $exists) {
    gh repo create "$login/$repo" --private --source . --push
} else {
    & $git remote remove origin 2>$null
    & $git remote add origin "https://github.com/$login/$repo.git"
    & $git push -u origin main --force
}

Write-Host "触发云端构建..."
gh workflow run build-ipa.yml -R "$login/$repo"
Start-Sleep -Seconds 8

$run = gh run list -R "$login/$repo" --workflow build-ipa.yml --limit 1 --json databaseId -q ".[0].databaseId"
if (-not $run) { Write-Host "没找到构建记录，请到 Actions 页面手动点 Run workflow"; exit 1 }
Write-Host "构建 run id = $run ，等待完成..."
gh run watch $run -R "$login/$repo" --exit-status

$out = Join-Path $env:TEMP ("myai-ipa-" + (Get-Date -Format 'HHmmss'))
gh run download $run -R "$login/$repo" -D $out
$ipa = Get-ChildItem $out -Recurse -Filter *.ipa | Select-Object -First 1
if (-not $ipa) { Write-Host "构建产物里没找到 .ipa"; exit 1 }

$dest = Join-Path ([Environment]::GetFolderPath('Desktop')) 'MyAI-unsigned.ipa'
Copy-Item $ipa.FullName $dest -Force
Write-Host "完成：$dest"
