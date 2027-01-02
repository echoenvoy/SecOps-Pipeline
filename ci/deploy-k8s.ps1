<#
.SYNOPSIS
    Stage 4 (Deploy) — Deploys Kubernetes manifests to kind-devsecops-lab, pins the
    Deployment image to the commit SHA tag, waits for rollout, and verifies /health
    through the ClusterIP Service DNS inside the cluster.
#>

[CmdletBinding()]
param (
    [string]$Namespace = "devsecops-app",
    [string]$Registry = "localhost:5000",
    [string]$ImageName = "target-app",
    [string]$ManifestsDir = "k8s",
    [string]$Tag = "",
    [string]$SecretName = "target-app-secret",
    [int]$RolloutTimeoutSec = 120
)

$ErrorActionPreference = "Stop"

if (-not $Tag) {
    $Tag = (git rev-parse --short HEAD 2>$null)
    if (-not $Tag) { $Tag = "local-dev" }
}
$targetImage = "${Registry}/${ImageName}:${Tag}"

function New-RandomSecretValue {
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    $bytes = New-Object byte[] 24
    $rng.GetBytes($bytes)
    return [Convert]::ToBase64String($bytes) -replace '[+/=]', ''
}

Write-Host "================================================================================" -ForegroundColor Cyan
Write-Host ">>> [DEPLOY] Kubernetes Rollout & Health Verification" -ForegroundColor Cyan
Write-Host "================================================================================" -ForegroundColor Cyan
Write-Host "Namespace    : $Namespace" -ForegroundColor Yellow
Write-Host "Target Image : $targetImage" -ForegroundColor Yellow
Write-Host "Manifests    : $ManifestsDir/" -ForegroundColor Yellow
Write-Host ""

# 1. Apply namespace first
& kubectl apply -f (Join-Path $ManifestsDir "namespace.yaml")
if ($LASTEXITCODE -ne 0) { exit 1 }

# 2. Ensure runtime Secret exists with generated random values (never committed to Git)
$prevEap = $ErrorActionPreference
$ErrorActionPreference = "Continue"
& kubectl -n $Namespace get secret $SecretName *> $null
$secretExists = ($LASTEXITCODE -eq 0)
$ErrorActionPreference = $prevEap

if (-not $secretExists) {
    $secKey = New-RandomSecretValue
    $jwtKey = New-RandomSecretValue
    $apiKey = New-RandomSecretValue
    & kubectl -n $Namespace create secret generic $SecretName `
        "--from-literal=APP_SECRET_KEY=$secKey" `
        "--from-literal=APP_JWT_SECRET=$jwtKey" `
        "--from-literal=APP_API_KEY=$apiKey" | Out-Null
    if ($LASTEXITCODE -ne 0) {
        Write-Host "[ERROR] Failed to create secret '$SecretName' in namespace '$Namespace'." -ForegroundColor Red
        exit 1
    }
    Write-Host "[OK] Created runtime Secret '$SecretName' with generated random values (no creds in Git)." -ForegroundColor Green
} else {
    Write-Host "[OK] Secret '$SecretName' already exists in namespace '$Namespace'." -ForegroundColor Yellow
}

# 3. Apply ConfigMap, Deployment, and Service manifests
& kubectl apply -f (Join-Path $ManifestsDir "configmap.yaml") -f (Join-Path $ManifestsDir "deployment.yaml") -f (Join-Path $ManifestsDir "service.yaml")
if ($LASTEXITCODE -ne 0) {
    Write-Host "[ERROR] kubectl apply failed." -ForegroundColor Red
    exit 1
}

# 4. Substitute image tag with the commit SHA tag (without mutating tracked YAML)
& kubectl -n $Namespace set image deployment/target-app "target-app=$targetImage"
if ($LASTEXITCODE -ne 0) {
    Write-Host "[ERROR] Failed to update Deployment image to $targetImage." -ForegroundColor Red
    exit 1
}

# 5. Wait for rollout completion
Write-Host "Waiting for rollout status (timeout ${RolloutTimeoutSec}s)..." -ForegroundColor DarkGray
& kubectl -n $Namespace rollout status deployment/target-app --timeout="${RolloutTimeoutSec}s"
if ($LASTEXITCODE -ne 0) {
    Write-Host "[ERROR] Rollout failed. Pod diagnostics:" -ForegroundColor Red
    & kubectl -n $Namespace get pods -o wide
    & kubectl -n $Namespace describe pods -l app=target-app | Select-Object -Last 40
    exit 1
}
Write-Host "[OK] Deployment rollout succeeded." -ForegroundColor Green

# 6. Verify running pod security context (UID 1000 / appuser) on the newly rolled-out ReplicaSet
$podName = ""
for ($i = 0; $i -lt 10; $i++) {
    $podsJson = (& kubectl -n $Namespace get pods -l app=target-app -o json) | ConvertFrom-Json
    $readyPod = $podsJson.items | Where-Object {
        -not $_.metadata.deletionTimestamp -and
        $_.status.phase -eq "Running" -and
        ($_.spec.containers | Where-Object { $_.image -eq $targetImage })
    } | Select-Object -First 1
    if ($readyPod) {
        $podName = $readyPod.metadata.name
        break
    }
    Start-Sleep -Seconds 2
}
if (-not $podName) {
    throw "Could not find a non-terminating Running pod with image '$targetImage'."
}
$podId = (& kubectl -n $Namespace exec $podName -- id).Trim()
Write-Host "[CHECK] Pod '$podName' id: $podId" -ForegroundColor DarkGray
if ($podId -match "uid=0\(") {
    Write-Host "[ERROR] Pod is running as root!" -ForegroundColor Red
    exit 1
}

# 7. Verify ClusterIP Service /health endpoint from inside the cluster
$svcHealthRaw = (& kubectl -n $Namespace exec $podName -- python -c "import urllib.request; print(urllib.request.urlopen('http://target-app.$Namespace.svc.cluster.local/health', timeout=5).read().decode())") -join " "
$svcHealth = $svcHealthRaw.Trim()
Write-Host "[CHECK] ClusterIP /health response: $svcHealth" -ForegroundColor Green
$healthJson = $null
try { $healthJson = $svcHealth | ConvertFrom-Json } catch { }
if (-not $healthJson -or $healthJson.status -ne "UP") {
    Write-Host "[ERROR] Healthcheck did not return status UP!" -ForegroundColor Red
    exit 1
}

Write-Host ""
& kubectl -n $Namespace get deployment,service,pods -o wide
Write-Host ""
Write-Host "[SUCCESS] Stage 4 deployment verified on namespace '$Namespace' ($targetImage)." -ForegroundColor Green
exit 0
