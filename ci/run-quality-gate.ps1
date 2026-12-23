<#
.SYNOPSIS
    SonarQube Quality Gate Scanner & Reporter for SecOps-Pipeline.
.DESCRIPTION
    Executes SonarQube static code quality & security analysis using the official
    sonarsource/sonar-scanner-cli Docker image attached to devsecops-net.
    Enforces -Dsonar.qualitygate.wait=true so a failing Quality Gate exits with code 1.
    Fetches metrics, issues, and security hotspots via SonarQube REST API and writes
    reports/sonarqube.json.
#>

[CmdletBinding()]
param (
    [string]$TargetDir = "app",
    [string]$ProjectKey = "",
    [string]$ProjectName = "",
    [string]$SonarContainerUrl = "http://sonarqube:9000",
    [string]$SonarApiUrl = "http://127.0.0.1:9000",
    [string]$DockerNetwork = "devsecops-net",
    [string]$ScannerImage = "sonarsource/sonar-scanner-cli:latest",
    [string]$TokenFile = "sonar-project.token",
    [string]$ReportsDir = "reports",
    [string]$JsonReport = ""
)

$ErrorActionPreference = "Continue"

# Auto-map ProjectKey and Report path for clean before/after comparisons
if (-not $ProjectKey) {
    if ($TargetDir -eq "app_remediated") {
        $ProjectKey = "target-app-remediated"
    } else {
        $ProjectKey = "target-app"
    }
}
if (-not $ProjectName) {
    if ($ProjectKey -eq "target-app-remediated") {
        $ProjectName = "SecOps-Pipeline Remediated App"
    } else {
        $ProjectName = "SecOps-Pipeline Target App"
    }
}
if (-not $JsonReport) {
    $JsonReport = Join-Path $ReportsDir "sonarqube-$ProjectKey.json"
}

Write-Host "================================================================================" -ForegroundColor Cyan
Write-Host ">>> [QUALITY GATE] Code Quality & Security Scan with SonarQube" -ForegroundColor Cyan
Write-Host "================================================================================" -ForegroundColor Cyan
Write-Host "Target directory : $TargetDir" -ForegroundColor Yellow
Write-Host "Project key      : $ProjectKey" -ForegroundColor Yellow
Write-Host "SonarQube URL    : $SonarContainerUrl (API: $SonarApiUrl)" -ForegroundColor Yellow
Write-Host "Report output    : $JsonReport" -ForegroundColor Yellow
Write-Host ""

# Ensure reports directory exists
if (-not (Test-Path $ReportsDir)) {
    New-Item -ItemType Directory -Path $ReportsDir -Force | Out-Null
}

# Resolve authentication token (env var first, then gitignored token file)
$token = $env:SONAR_TOKEN
if (-not $token -and (Test-Path $TokenFile)) {
    $token = (Get-Content $TokenFile -Raw).Trim()
}
if (-not $token) {
    Write-Host "[ERROR] SONAR_TOKEN is not set and '$TokenFile' was not found." -ForegroundColor Red
    Write-Host "Run security/sonar/setup-sonarqube.ps1 first or set `$env:SONAR_TOKEN." -ForegroundColor Red
    exit 1
}

# Verify SonarQube server is reachable and UP
try {
    $sysStatus = Invoke-RestMethod -Uri "$SonarApiUrl/api/system/status" -TimeoutSec 5
    if ($sysStatus.status -ne "UP") {
        Write-Host "[ERROR] SonarQube server status is '$($sysStatus.status)', expected 'UP'." -ForegroundColor Red
        exit 1
    }
} catch {
    Write-Host "[ERROR] Cannot reach SonarQube at $SonarApiUrl. Start it with:" -ForegroundColor Red
    Write-Host "        docker compose -f security/sonar/docker-compose.yml up -d" -ForegroundColor Red
    exit 1
}

# Execute sonar-scanner via official Docker image
$workspacePath = (Get-Location).Path
$scanStart = Get-Date

Write-Host "Running sonar-scanner container against '$TargetDir'..." -ForegroundColor DarkGray
$env:SONAR_TOKEN = $token
& docker run --rm `
    --network $DockerNetwork `
    -e SONAR_TOKEN `
    -e "SONAR_HOST_URL=$SonarContainerUrl" `
    -v "${workspacePath}:/usr/src" `
    -w /usr/src `
    $ScannerImage `
    "-Dsonar.projectKey=$ProjectKey" `
    "-Dsonar.projectName=$ProjectName" `
    "-Dsonar.sources=$TargetDir" `
    "-Dsonar.qualitygate.wait=true" `
    "-Dsonar.qualitygate.timeout=120"

$scannerExitCode = $LASTEXITCODE
$scanDuration = [Math]::Round(((Get-Date) - $scanStart).TotalSeconds, 2)

Write-Host ""
Write-Host "SonarQube scan finished in $scanDuration seconds (scanner exit code $scannerExitCode)." -ForegroundColor DarkGray

# Build Basic Auth header using token (for reading API summary)
$tokBytes = [System.Text.Encoding]::UTF8.GetBytes("${token}:")
$apiHeaders = @{ Authorization = "Basic $([Convert]::ToBase64String($tokBytes))" }

# Fetch executive summary via REST API
$gateStatus = "UNKNOWN"
try {
    $qg = Invoke-RestMethod -Uri "$SonarApiUrl/api/qualitygates/project_status?projectKey=$([uri]::EscapeDataString($ProjectKey))" -Headers $apiHeaders -TimeoutSec 10
    $gateStatus = $qg.projectStatus.status

    $metricsList = "bugs,vulnerabilities,code_smells,security_hotspots,security_hotspots_reviewed,sqale_rating,reliability_rating,security_rating,duplicated_lines_density,ncloc"
    $measuresResp = Invoke-RestMethod -Uri "$SonarApiUrl/api/measures/component?component=$([uri]::EscapeDataString($ProjectKey))&metricKeys=$metricsList" -Headers $apiHeaders -TimeoutSec 10
    $metricsMap = @{}
    foreach ($m in $measuresResp.component.measures) {
        $metricsMap[$m.metric] = $m.value
    }

    $ratingMap = @{ "1.0" = "A"; "2.0" = "B"; "3.0" = "C"; "4.0" = "D"; "5.0" = "E"; "1" = "A"; "2" = "B"; "3" = "C"; "4" = "D"; "5" = "E" }
    function Format-Rating([string]$Val) {
        if ($Val -and $ratingMap.ContainsKey($Val)) { return $ratingMap[$Val] }
        return $(if ($Val) { $Val } else { "N/A" })
    }

    # Fetch issues and hotspots for report detail
    $issuesResp = $null
    $hotspotsResp = $null
    try {
        $issuesResp = Invoke-RestMethod -Uri "$SonarApiUrl/api/issues/search?componentKeys=$([uri]::EscapeDataString($ProjectKey))&resolved=false&ps=100" -Headers $apiHeaders -TimeoutSec 10
    } catch { }
    try {
        $hotspotsResp = Invoke-RestMethod -Uri "$SonarApiUrl/api/hotspots/search?projectKey=$([uri]::EscapeDataString($ProjectKey))&ps=100" -Headers $apiHeaders -TimeoutSec 10
    } catch { }

    Write-Host ""
    Write-Host "--------------------------------------------------------------------------------" -ForegroundColor Cyan
    Write-Host "SONARQUBE QUALITY GATE SUMMARY ($ProjectKey)" -ForegroundColor Cyan
    Write-Host "--------------------------------------------------------------------------------" -ForegroundColor Cyan
    Write-Host ("Quality Gate Status     : " + $gateStatus) -ForegroundColor $(if ($gateStatus -eq "OK") { "Green" } else { "Red" })
    Write-Host ("Lines of Code (ncloc)   : " + $metricsMap["ncloc"]) -ForegroundColor White
    Write-Host ("Bugs                    : " + $metricsMap["bugs"] + " (Reliability: " + (Format-Rating $metricsMap["reliability_rating"]) + ")") -ForegroundColor White
    Write-Host ("Vulnerabilities         : " + $metricsMap["vulnerabilities"] + " (Security: " + (Format-Rating $metricsMap["security_rating"]) + ")") -ForegroundColor White
    Write-Host ("Security Hotspots       : " + $metricsMap["security_hotspots"] + " (Reviewed: " + $(if ($metricsMap["security_hotspots_reviewed"]) { $metricsMap["security_hotspots_reviewed"] + "%" } else { "N/A" }) + ")") -ForegroundColor White
    Write-Host ("Code Smells             : " + $metricsMap["code_smells"] + " (Maintainability: " + (Format-Rating $metricsMap["sqale_rating"]) + ")") -ForegroundColor White
    Write-Host ("Duplicated Lines (%)    : " + $metricsMap["duplicated_lines_density"] + "%") -ForegroundColor White
    Write-Host "--------------------------------------------------------------------------------" -ForegroundColor Cyan

    if ($qg.projectStatus.conditions.Count -gt 0) {
        Write-Host "Quality Gate Conditions:" -ForegroundColor White
        foreach ($cond in $qg.projectStatus.conditions) {
            $cColor = if ($cond.status -eq "OK") { "Green" } else { "Red" }
            Write-Host ("  - [{0}] {1}: actual={2}, threshold={3}" -f $cond.status, $cond.metricKey, $cond.actualValue, $cond.errorThreshold) -ForegroundColor $cColor
        }
    }

    if ($issuesResp -and $issuesResp.issues.Count -gt 0) {
        Write-Host ""
        Write-Host "Issues Detected ($($issuesResp.total)):" -ForegroundColor Yellow
        foreach ($iss in $issuesResp.issues) {
            $iColor = if ($iss.type -eq "VULNERABILITY") { "Red" } elseif ($iss.type -eq "BUG") { "Yellow" } else { "Gray" }
            Write-Host ("  - [{0}/{1}] {2} @ {3}:{4} -> {5}" -f $iss.type, $iss.severity, $iss.rule, $iss.component, $iss.line, $iss.message) -ForegroundColor $iColor
        }
    }

    if ($hotspotsResp -and $hotspotsResp.hotspots.Count -gt 0) {
        Write-Host ""
        Write-Host "Security Hotspots Detected:" -ForegroundColor Yellow
        foreach ($h in $hotspotsResp.hotspots) {
            Write-Host ("  - [{0}] {1} : Line {2} -> {3}" -f $h.vulnerabilityProbability, $h.component, $h.line, $h.message) -ForegroundColor Gray
        }
    }

    # Save structured JSON report
    $reportObj = [ordered]@{
        timestamp       = (Get-Date -Format "o")
        projectKey      = $ProjectKey
        targetDir       = $TargetDir
        durationSeconds = $scanDuration
        qualityGate     = $qg.projectStatus
        metrics         = $metricsMap
        issuesCount     = $(if ($issuesResp) { $issuesResp.total } else { 0 })
        issues          = $(if ($issuesResp) { $issuesResp.issues } else { @() })
        hotspotsCount   = $(if ($hotspotsResp) { $hotspotsResp.paging.total } else { 0 })
        hotspots        = $(if ($hotspotsResp) { $hotspotsResp.hotspots } else { @() })
        dashboardUrl    = "$SonarApiUrl/dashboard?id=$ProjectKey"
    }
    $reportObj | ConvertTo-Json -Depth 6 | Set-Content -Path $JsonReport -Encoding UTF8
    Write-Host ""
    Write-Host "Report saved to: $JsonReport" -ForegroundColor DarkGray
    Write-Host "Dashboard URL  : $SonarApiUrl/dashboard?id=$ProjectKey" -ForegroundColor Cyan
} catch {
    Write-Host "[WARNING] Could not fetch extended metrics via API: $_" -ForegroundColor Yellow
}

Write-Host ""
if ($scannerExitCode -ne 0 -or $gateStatus -eq "ERROR") {
    Write-Host "[PIPELINE GATE FAILED] SonarQube Quality Gate status: $gateStatus (scanner exit code $scannerExitCode)." -ForegroundColor Red
    Write-Host "Shift-Left Quality Gate Enforced: Blocking subsequent build and deployment stages." -ForegroundColor Red
    exit 1
} else {
    Write-Host "[PIPELINE GATE PASSED] SonarQube Quality Gate status: $gateStatus." -ForegroundColor Green
    exit 0
}
