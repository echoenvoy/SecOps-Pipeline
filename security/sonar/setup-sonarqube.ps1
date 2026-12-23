<#
.SYNOPSIS
    Bootstraps the local SonarQube Community Edition instance for Phase 4.
.DESCRIPTION
    Idempotently:
    1. Waits for SonarQube to reach status UP.
    2. Rotates the default admin password (stored only in gitignored sonar-admin.env).
    3. Creates/updates the 'SecOps-Strict' Quality Gate from quality-gate-policy.json.
    4. Creates 'target-app' and 'target-app-remediated' projects and binds the gate.
    5. Generates a global analysis token saved only to gitignored sonar-project.token.
#>

[CmdletBinding()]
param (
    [string]$HostUrl = "http://127.0.0.1:9000",
    [string]$PolicyFile = "security/sonar/quality-gate-policy.json",
    [string]$TokenFile = "sonar-project.token",
    [string]$AdminEnvFile = "sonar-admin.env",
    [string]$TokenName = "secops-pipeline-token",
    [string[]]$ProjectKeys = @("target-app", "target-app-remediated"),
    [string]$AdminPassword = ""
)

$ErrorActionPreference = "Stop"

function New-AuthHeaders {
    param ([string]$User, [string]$Password)
    $pair = "${User}:${Password}"
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($pair)
    $encoded = [Convert]::ToBase64String($bytes)
    return @{ Authorization = "Basic $encoded" }
}

function Test-SonarAuth {
    param ([string]$User, [string]$Password)
    try {
        $headers = New-AuthHeaders -User $User -Password $Password
        $res = Invoke-RestMethod -Uri "$HostUrl/api/authentication/validate" -Headers $headers -TimeoutSec 5
        return [bool]$res.valid
    } catch {
        return $false
    }
}

function New-RandomPassword {
    $upper = "ABCDEFGHJKLMNPQRSTUVWXYZ"
    $lower = "abcdefghijkmnopqrstuvwxyz"
    $digit = "23456789"
    $spec  = "!@#%^&*_-="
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
    for ($i = 4; $i -lt 20; $i++) {
        $chars += $all[$buf[$i] % $all.Length]
    }
    return -join $chars
}

Write-Host "================================================================================" -ForegroundColor Cyan
Write-Host ">>> [SONARQUBE SETUP] Bootstrapping Local SonarQube Lab" -ForegroundColor Cyan
Write-Host "================================================================================" -ForegroundColor Cyan

# 1. Verify SonarQube is UP
$status = Invoke-RestMethod -Uri "$HostUrl/api/system/status" -TimeoutSec 5
if ($status.status -ne "UP") {
    throw "SonarQube is not UP (current status: $($status.status))."
}
Write-Host "[OK] SonarQube is UP (version $($status.version))." -ForegroundColor Green

# 2. Resolve admin credentials without hardcoding passwords
$resolvedPass = $AdminPassword
if (-not $resolvedPass -and $env:SONAR_ADMIN_PASSWORD) {
    $resolvedPass = $env:SONAR_ADMIN_PASSWORD
}
if (-not $resolvedPass -and (Test-Path $AdminEnvFile)) {
    $line = Get-Content $AdminEnvFile | Where-Object { $_ -match "^SONAR_ADMIN_PASSWORD=" } | Select-Object -First 1
    if ($line) {
        $resolvedPass = $line.Substring("SONAR_ADMIN_PASSWORD=".Length).Trim()
    }
}

if ($resolvedPass -and (Test-SonarAuth -User "admin" -Password $resolvedPass)) {
    Write-Host "[OK] Authenticated with existing admin password." -ForegroundColor Green
} elseif (Test-SonarAuth -User "admin" -Password "admin") {
    $newPass = if ($resolvedPass) { $resolvedPass } else { New-RandomPassword }
    $defaultHeaders = New-AuthHeaders -User "admin" -Password "admin"
    $changeBody = @{
        login            = "admin"
        previousPassword = "admin"
        password         = $newPass
    }
    Invoke-RestMethod -Method Post -Uri "$HostUrl/api/users/change_password" -Headers $defaultHeaders -Body $changeBody | Out-Null
    Set-Content -Path $AdminEnvFile -Value "SONAR_ADMIN_PASSWORD=$newPass" -NoNewline
    $resolvedPass = $newPass
    Write-Host "[OK] Default admin password rotated and saved locally to '$AdminEnvFile' (gitignored)." -ForegroundColor Green
} else {
    throw "Could not authenticate to SonarQube as 'admin'. Set SONAR_ADMIN_PASSWORD or check '$AdminEnvFile'."
}

$headers = New-AuthHeaders -User "admin" -Password $resolvedPass

# 3. Create / update Quality Gate from policy JSON
if (-not (Test-Path $PolicyFile)) {
    throw "Quality Gate policy file not found: $PolicyFile"
}
$policy = Get-Content $PolicyFile -Raw | ConvertFrom-Json
$gateName = $policy.name

$gatesList = Invoke-RestMethod -Uri "$HostUrl/api/qualitygates/list" -Headers $headers
$existingGate = $gatesList.qualitygates | Where-Object { $_.name -eq $gateName } | Select-Object -First 1

if (-not $existingGate) {
    $created = Invoke-RestMethod -Method Post -Uri "$HostUrl/api/qualitygates/create" -Headers $headers -Body @{ name = $gateName }
    Write-Host "[OK] Created Quality Gate '$gateName'." -ForegroundColor Green
} else {
    Write-Host "[OK] Quality Gate '$gateName' already exists; syncing conditions..." -ForegroundColor Yellow
    $details = Invoke-RestMethod -Uri "$HostUrl/api/qualitygates/show?name=$([uri]::EscapeDataString($gateName))" -Headers $headers
    foreach ($c in $details.conditions) {
        Invoke-RestMethod -Method Post -Uri "$HostUrl/api/qualitygates/delete_condition" -Headers $headers -Body @{ id = $c.id } | Out-Null
    }
}

foreach ($cond in $policy.conditions) {
    $condBody = @{
        gateName = $gateName
        metric   = $cond.metric
        op       = $cond.op
        error    = $cond.error
    }
    Invoke-RestMethod -Method Post -Uri "$HostUrl/api/qualitygates/create_condition" -Headers $headers -Body $condBody | Out-Null
    Write-Host ("     + Condition: {0} {1} {2}" -f $cond.metric, $cond.op, $cond.error) -ForegroundColor DarkGray
}
Write-Host "[OK] Quality Gate '$gateName' configured with $($policy.conditions.Count) condition(s)." -ForegroundColor Green

# 4. Ensure projects exist and select the Quality Gate
foreach ($key in $ProjectKeys) {
    $search = Invoke-RestMethod -Uri "$HostUrl/api/projects/search?projects=$([uri]::EscapeDataString($key))" -Headers $headers
    if ($search.paging.total -eq 0) {
        $displayName = if ($key -eq "target-app") { "SecOps-Pipeline Target App" } else { "SecOps-Pipeline Remediated App" }
        Invoke-RestMethod -Method Post -Uri "$HostUrl/api/projects/create" -Headers $headers -Body @{
            project = $key
            name    = $displayName
        } | Out-Null
        Write-Host "[OK] Created SonarQube project '$key'." -ForegroundColor Green
    } else {
        Write-Host "[OK] SonarQube project '$key' already exists." -ForegroundColor Yellow
    }

    Invoke-RestMethod -Method Post -Uri "$HostUrl/api/qualitygates/select" -Headers $headers -Body @{
        projectKey = $key
        gateName   = $gateName
    } | Out-Null
    Write-Host "     -> Bound Quality Gate '$gateName' to '$key'." -ForegroundColor DarkGray
}

# 5. Generate analysis token if not already present (stored in gitignored file)
$needNewToken = $true
if (Test-Path $TokenFile) {
    $existingTok = (Get-Content $TokenFile -Raw).Trim()
    if ($existingTok) {
        $tokHeaders = New-AuthHeaders -User $existingTok -Password ""
        try {
            $val = Invoke-RestMethod -Uri "$HostUrl/api/authentication/validate" -Headers $tokHeaders -TimeoutSec 5
            if ($val.valid) {
                $needNewToken = $false
                Write-Host "[OK] Existing valid analysis token found in '$TokenFile' (gitignored)." -ForegroundColor Green
            }
        } catch {
            $needNewToken = $true
        }
    }
}

if ($needNewToken) {
    # Revoke prior token with same name if present
    try {
        Invoke-RestMethod -Method Post -Uri "$HostUrl/api/user_tokens/revoke" -Headers $headers -Body @{ name = $TokenName } | Out-Null
    } catch { }

    $tokResp = Invoke-RestMethod -Method Post -Uri "$HostUrl/api/user_tokens/generate" -Headers $headers -Body @{
        name = $TokenName
        type = "GLOBAL_ANALYSIS_TOKEN"
    }
    Set-Content -Path $TokenFile -Value $tokResp.token -NoNewline
    Write-Host "[OK] Generated GLOBAL_ANALYSIS_TOKEN '$TokenName' and saved to '$TokenFile' (gitignored)." -ForegroundColor Green
}

Write-Host ""
Write-Host "[SUCCESS] SonarQube bootstrap completed!" -ForegroundColor Green
Write-Host "Dashboard URL : $HostUrl" -ForegroundColor Cyan
Write-Host "Token file    : $TokenFile (gitignored — NEVER commit)" -ForegroundColor Cyan
Write-Host "Admin creds   : $AdminEnvFile (gitignored — NEVER commit)" -ForegroundColor Cyan
