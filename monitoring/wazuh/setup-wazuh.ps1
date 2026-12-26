<#
.SYNOPSIS
    Bootstraps secrets, bcrypt hashes, dashboard API config, and TLS certificates
    for the local Wazuh v4.9.0 single-node stack.
.DESCRIPTION
    Idempotently creates ONLY gitignored local files:
      - monitoring/wazuh/.env
      - monitoring/wazuh/config/wazuh_indexer/internal_users.yml
      - monitoring/wazuh/config/wazuh_dashboard/wazuh.yml
      - monitoring/wazuh/config/wazuh_indexer_ssl_certs/*.pem
    No passwords or private keys are ever committed to Git.
#>

[CmdletBinding()]
param (
    [string]$BaseDir = "monitoring/wazuh",
    [string]$CertsImage = "wazuh/wazuh-certs-generator:0.0.2"
)

$ErrorActionPreference = "Stop"

function New-WazuhPassword {
    # Satisfies Wazuh API & OpenSearch complexity: upper, lower, digit, special (._-*+@)
    $upper = "ABCDEFGHJKLMNPQRSTUVWXYZ"
    $lower = "abcdefghijkmnopqrstuvwxyz"
    $digit = "23456789"
    $spec  = "._-*+@"
    $all   = $upper + $lower + $digit + $spec
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    $buf = New-Object byte[] 24
    $rng.GetBytes($buf)
    $chars = @(
        $upper[$buf[0] % $upper.Length],
        $lower[$buf[1] % $lower.Length],
        $digit[$buf[2] % $digit.Length],
        $spec[$buf[3] % $spec.Length]
    )
    for ($i = 4; $i -lt 18; $i++) {
        $chars += $all[$buf[$i] % $all.Length]
    }
    return -join $chars
}

function Get-BcryptHash {
    param ([string]$Plaintext)
    $hash = & python -c "import bcrypt, sys; h = bcrypt.hashpw(sys.argv[1].encode(), bcrypt.gensalt(rounds=12)).decode(); print(h.replace('`$2b`$', '`$2a`$'))" $Plaintext
    if ($LASTEXITCODE -ne 0 -or -not $hash) {
        throw "Failed to compute bcrypt hash via Python (ensure 'bcrypt' package is installed)."
    }
    return $hash.Trim()
}

Write-Host "================================================================================" -ForegroundColor Cyan
Write-Host ">>> [WAZUH SETUP] Bootstrapping Secrets, Configs & TLS Certificates (v4.9.0)" -ForegroundColor Cyan
Write-Host "================================================================================" -ForegroundColor Cyan

$envFile = Join-Path $BaseDir ".env"
$certsDir = Join-Path $BaseDir "config/wazuh_indexer_ssl_certs"
$internalUsersFile = Join-Path $BaseDir "config/wazuh_indexer/internal_users.yml"
$dashboardWazuhYml = Join-Path $BaseDir "config/wazuh_dashboard/wazuh.yml"
$certsConfig = (Resolve-Path (Join-Path $BaseDir "config/certs.yml")).Path

# 1. Generate or load .env
if (-not (Test-Path $envFile)) {
    $indexerPass = New-WazuhPassword
    $apiPass = New-WazuhPassword
    $dashPass = New-WazuhPassword
    $envContent = @"
WAZUH_INDEXER_PASSWORD=$indexerPass
WAZUH_API_PASSWORD=$apiPass
WAZUH_DASHBOARD_PASSWORD=$dashPass
"@
    Set-Content -Path $envFile -Value $envContent -Encoding ASCII
    Write-Host "[OK] Generated random passwords in '$envFile' (gitignored)." -ForegroundColor Green
} else {
    Write-Host "[OK] Reusing existing '$envFile' (gitignored)." -ForegroundColor Yellow
    $kv = @{}
    Get-Content $envFile | ForEach-Object {
        if ($_ -match "^([A-Z0-9_]+)=(.+)$") { $kv[$matches[1]] = $matches[2].Trim() }
    }
    $indexerPass = $kv["WAZUH_INDEXER_PASSWORD"]
    $apiPass = $kv["WAZUH_API_PASSWORD"]
    $dashPass = $kv["WAZUH_DASHBOARD_PASSWORD"]
}

# 2. Generate internal_users.yml with bcrypt hashes
if (-not (Test-Path $internalUsersFile)) {
    Write-Host "Computing bcrypt hashes for internal_users.yml..." -ForegroundColor DarkGray
    $adminHash = Get-BcryptHash -Plaintext $indexerPass
    $dashHash = Get-BcryptHash -Plaintext $dashPass
    $roHash = Get-BcryptHash -Plaintext (New-WazuhPassword)
    $usersYml = @"
---
_meta:
  type: "internalusers"
  config_version: 2

admin:
  hash: "$adminHash"
  reserved: true
  backend_roles:
  - "admin"
  description: "Wazuh indexer admin user"

kibanaserver:
  hash: "$dashHash"
  reserved: true
  description: "Wazuh dashboard kibanaserver user"

kibanaro:
  hash: "$roHash"
  reserved: false
  backend_roles:
  - "kibanauser"
  - "readall"
  description: "Wazuh dashboard read-only user"
"@
    Set-Content -Path $internalUsersFile -Value $usersYml -Encoding ASCII
    Write-Host "[OK] Generated '$internalUsersFile' (gitignored)." -ForegroundColor Green
} else {
    Write-Host "[OK] Reusing existing '$internalUsersFile'." -ForegroundColor Yellow
}

# 3. Generate wazuh.yml for dashboard API auth
$wazuhYml = @"
hosts:
  - 1513629884013:
      url: "https://wazuh.manager"
      port: 55000
      username: wazuh-wui
      password: "$apiPass"
      run_as: false
"@
Set-Content -Path $dashboardWazuhYml -Value $wazuhYml -Encoding ASCII
Write-Host "[OK] Generated '$dashboardWazuhYml' (gitignored)." -ForegroundColor Green

# 4. Generate TLS certificates via official wazuh-certs-generator
if (-not (Test-Path (Join-Path $certsDir "root-ca.pem"))) {
    New-Item -ItemType Directory -Path $certsDir -Force | Out-Null
    $certsAbs = (Resolve-Path $certsDir).Path
    Write-Host "Generating TLS certificates using $CertsImage..." -ForegroundColor DarkGray
    & docker run --rm `
        -v "${certsAbs}:/certificates/" `
        -v "${certsConfig}:/config/certs.yml:ro" `
        $CertsImage
    if ($LASTEXITCODE -ne 0) {
        throw "wazuh-certs-generator failed with exit code $LASTEXITCODE"
    }
    Write-Host "[OK] Generated TLS certificates in '$certsDir' (gitignored)." -ForegroundColor Green
} else {
    Write-Host "[OK] Reusing existing TLS certificates in '$certsDir'." -ForegroundColor Yellow
}

Write-Host ""
Write-Host "[SUCCESS] Wazuh bootstrap complete. Start the stack with:" -ForegroundColor Green
Write-Host "  docker compose -f monitoring/wazuh/docker-compose.yml up -d" -ForegroundColor Cyan
