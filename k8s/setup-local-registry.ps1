<#
.SYNOPSIS
    Starts the local container registry and configures the kind cluster to pull from it.
.DESCRIPTION
    Idempotently:
    1. Starts registry:2 on devsecops-net (127.0.0.1:5000 -> registry:5000).
    2. Configures containerd on the kind node to mirror localhost:5000 -> http://registry:5000.
    3. Applies the standard kube-public/local-registry-hosting ConfigMap.
#>

[CmdletBinding()]
param (
    [string]$KindNode = "devsecops-lab-control-plane",
    [string]$ComposeFile = "docker/docker-compose.registry.yml",
    [string]$RegistryName = "registry",
    [int]$RegistryPort = 5000
)

$ErrorActionPreference = "Stop"

Write-Host "================================================================================" -ForegroundColor Cyan
Write-Host ">>> [REGISTRY SETUP] Local Registry + kind containerd Integration" -ForegroundColor Cyan
Write-Host "================================================================================" -ForegroundColor Cyan

# 1. Start local registry via Docker Compose
& docker compose -f $ComposeFile up -d
if ($LASTEXITCODE -ne 0) {
    throw "Failed to start local registry via $ComposeFile"
}

$ready = $false
for ($i = 0; $i -lt 15; $i++) {
    try {
        Invoke-RestMethod -Uri "http://127.0.0.1:$RegistryPort/v2/" -TimeoutSec 3 | Out-Null
        $ready = $true
        break
    } catch {
        Start-Sleep -Seconds 2
    }
}
if (-not $ready) {
    throw "Registry did not become ready on http://127.0.0.1:$RegistryPort/v2/"
}
Write-Host "[OK] Local registry is reachable at http://127.0.0.1:$RegistryPort/v2/." -ForegroundColor Green

# 2. Configure containerd inside the kind node to resolve localhost:5000 -> http://registry:5000
#    Note: pipe TOML via stdin (`docker exec -i`) to avoid PowerShell 5.1 stripping inner double quotes.
$cfgNow = (& docker exec $KindNode cat /etc/containerd/config.toml) -join "`n"
$restartContainerd = $false
if ($cfgNow -notmatch 'config_path\s*=\s*"/etc/containerd/certs\.d"') {
    # Remove any prior unquoted malformed registry block if present, then append valid TOML
    $cleanCfg = ($cfgNow -replace '(?ms)\n*\[plugins\.io\.containerd\.grpc\.v1\.cri\.registry\].*$', '').TrimEnd() + "`n`n" +
        '[plugins."io.containerd.grpc.v1.cri".registry]' + "`n" +
        '  config_path = "/etc/containerd/certs.d"' + "`n"
    $cleanCfg | & docker exec -i $KindNode sh -c "cat > /etc/containerd/config.toml"
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to write /etc/containerd/config.toml on $KindNode"
    }
    $restartContainerd = $true
    Write-Host "[OK] Added certs.d config_path to containerd on $KindNode." -ForegroundColor Green
} else {
    Write-Host "[OK] containerd already references /etc/containerd/certs.d." -ForegroundColor Yellow
}

$hostsToml = "[host.`"http://${RegistryName}:$RegistryPort`"]`n"
& docker exec $KindNode mkdir -p "/etc/containerd/certs.d/localhost:$RegistryPort"
$hostsToml | & docker exec -i $KindNode sh -c "cat > /etc/containerd/certs.d/localhost:$RegistryPort/hosts.toml"
if ($LASTEXITCODE -ne 0) {
    throw "Failed to write hosts.toml on $KindNode"
}
Write-Host "[OK] Configured localhost:$RegistryPort mirror -> http://${RegistryName}:$RegistryPort." -ForegroundColor Green

if ($restartContainerd) {
    Write-Host "Restarting containerd inside $KindNode..." -ForegroundColor DarkGray
    & docker exec $KindNode systemctl restart containerd
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to restart containerd on $KindNode"
    }
    & kubectl wait --for=condition=Ready "node/$KindNode" --timeout=60s
    if ($LASTEXITCODE -ne 0) {
        throw "Node $KindNode did not return to Ready after restarting containerd."
    }
    Write-Host "[OK] Node $KindNode is Ready." -ForegroundColor Green
}

# 3. Publish standard local-registry-hosting ConfigMap in kube-public
$cmYaml = @"
apiVersion: v1
kind: ConfigMap
metadata:
  name: local-registry-hosting
  namespace: kube-public
data:
  localRegistryHosting.v1: |
    host: "localhost:$RegistryPort"
    help: "https://kind.sigs.k8s.io/docs/user/local-registry/"
"@
$cmYaml | & kubectl apply -f - | Out-Null
if ($LASTEXITCODE -ne 0) {
    throw "Failed to apply kube-public/local-registry-hosting ConfigMap"
}
Write-Host "[OK] Applied kube-public/local-registry-hosting ConfigMap." -ForegroundColor Green
Write-Host "[SUCCESS] Local registry setup complete." -ForegroundColor Green
