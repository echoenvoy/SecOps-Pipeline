<#
.SYNOPSIS
    Stage 3 (Build) — Builds the hardened Docker image, verifies non-root execution,
    tags with the current Git commit SHA, and pushes to the local registry.
#>

[CmdletBinding()]
param (
    [string]$Registry = "localhost:5000",
    [string]$ImageName = "target-app",
    [string]$Dockerfile = "docker/Dockerfile",
    [string]$Tag = "",
    [switch]$SkipPush = $false
)

$ErrorActionPreference = "Stop"

if (-not $Tag) {
    $Tag = (git rev-parse --short HEAD 2>$null)
    if (-not $Tag) { $Tag = "local-dev" }
}

$fullImage = "${Registry}/${ImageName}:${Tag}"
$latestImage = "${Registry}/${ImageName}:latest"

Write-Host "================================================================================" -ForegroundColor Cyan
Write-Host ">>> [BUILD] Hardened Docker Image Build & Push" -ForegroundColor Cyan
Write-Host "================================================================================" -ForegroundColor Cyan
Write-Host "Dockerfile    : $Dockerfile" -ForegroundColor Yellow
Write-Host "Commit Image  : $fullImage" -ForegroundColor Yellow
Write-Host "Latest Alias  : $latestImage" -ForegroundColor Yellow
Write-Host ""

# 1. Build image
$buildStart = Get-Date
& docker build -t $fullImage -t $latestImage -f $Dockerfile .
if ($LASTEXITCODE -ne 0) {
    Write-Host "[ERROR] Docker build failed (exit code $LASTEXITCODE)." -ForegroundColor Red
    exit 1
}
$buildDuration = [Math]::Round(((Get-Date) - $buildStart).TotalSeconds, 2)
Write-Host "[OK] Built image in ${buildDuration}s." -ForegroundColor Green

# 2. Verify non-root user inside the built image
$imgUser = (& docker inspect --format "{{.Config.User}}" $fullImage).Trim()
$imgId = (& docker run --rm --entrypoint id $fullImage).Trim()
Write-Host "[CHECK] Configured USER : $imgUser" -ForegroundColor DarkGray
Write-Host "[CHECK] Runtime id      : $imgId" -ForegroundColor DarkGray
if ($imgUser -eq "" -or $imgUser -eq "root" -or $imgUser -eq "0" -or $imgId -match "uid=0\(") {
    Write-Host "[ERROR] Security violation: container image runs as root!" -ForegroundColor Red
    exit 1
}
Write-Host "[OK] Verified non-root execution ($imgId)." -ForegroundColor Green

# 3. Push to local registry
if (-not $SkipPush) {
    Write-Host "Pushing $fullImage and $latestImage..." -ForegroundColor DarkGray
    & docker push $fullImage
    if ($LASTEXITCODE -ne 0) {
        Write-Host "[ERROR] Failed to push $fullImage to $Registry." -ForegroundColor Red
        Write-Host "Ensure local registry is running: powershell k8s/setup-local-registry.ps1" -ForegroundColor Red
        exit 1
    }
    & docker push $latestImage
    if ($LASTEXITCODE -ne 0) {
        Write-Host "[ERROR] Failed to push $latestImage to $Registry." -ForegroundColor Red
        exit 1
    }

    # Query registry catalog tags
    try {
        $regApi = $Registry -replace "^localhost:", "127.0.0.1:"
        $tagsResp = Invoke-RestMethod -Uri "http://$regApi/v2/$ImageName/tags/list" -TimeoutSec 5
        Write-Host ("[OK] Registry tags for '{0}': {1}" -f $ImageName, ($tagsResp.tags -join ", ")) -ForegroundColor Green
    } catch {
        Write-Host "[WARNING] Push succeeded, could not query tags list: $_" -ForegroundColor Yellow
    }
}

Write-Host "[SUCCESS] Stage 3 build completed for $fullImage." -ForegroundColor Green
exit 0
