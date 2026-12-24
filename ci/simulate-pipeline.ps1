<#
.SYNOPSIS
    Local DevSecOps CI/CD Pipeline Simulator.
.DESCRIPTION
    Executes the 4-stage pipeline skeleton locally to validate:
    1. Stage sequencing (sast -> quality-gate -> build -> deploy).
    2. Dependency gating (failure in earlier stage halts subsequent stages).
    3. Proper execution order and environment contract.
    4. Real SAST Semgrep scanning and reporting (Phase 3).
    5. Real SonarQube Quality Gate scanning and enforcement (Phase 4).
    6. Real Docker build/push and Kubernetes deployment rollout (Phase 5).
#>

[CmdletBinding()]
param (
    [switch]$RealSast = $false,
    [switch]$RealQualityGate = $false,
    [switch]$RealBuild = $false,
    [switch]$RealDeploy = $false,
    [string]$TargetDir = "app",
    [switch]$FailOnSast = $false,
    [switch]$FailOnQualityGate = $false,
    [switch]$FailOnBuild = $false
)

$ErrorActionPreference = "Stop"

function Write-StageHeader {
    param ([string]$StageNumber, [string]$StageName, [string]$Tool)
    Write-Host ""
    Write-Host "================================================================================" -ForegroundColor Cyan
    Write-Host (">>> STAGE " + $StageNumber + ": " + $StageName) -ForegroundColor Cyan
    Write-Host (">>> Planned Tool: " + $Tool) -ForegroundColor DarkGray
    Write-Host "================================================================================" -ForegroundColor Cyan
}

function Run-Pipeline {
    $commitSha = $(git rev-parse --short HEAD 2>$null)
    if (-not $commitSha) { $commitSha = "local-dev" }

    Write-Host "Starting DevSecOps CI/CD Pipeline Simulation..." -ForegroundColor Yellow
    Write-Host "Commit SHA: $commitSha"
    Write-Host "Workspace:  $PWD"
    Write-Host "Timestamp:  $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"

    # -------------------------------------------------------------
    # Stage 1: SAST
    # -------------------------------------------------------------
    Write-StageHeader "1" "Static Application Security Testing (SAST)" "Semgrep"

    if ($RealSast) {
        Write-Host "Invoking live SAST scan via ci/run-sast.ps1 against target '$TargetDir'..." -ForegroundColor Yellow
        $sastScript = Join-Path $PSScriptRoot "run-sast.ps1"
        
        & powershell -ExecutionPolicy Bypass -File "$sastScript" -TargetDir "$TargetDir" -ConfigFiles @("security/semgrep/rules.yml")
        $sastExitCode = $LASTEXITCODE
        if ($sastExitCode -ne 0) {
            Write-Host ""
            Write-Host "[ERROR] Real SAST scan failed (Semgrep gate exit code $sastExitCode)." -ForegroundColor Red
            Write-Host "Pipeline execution HALTED at Stage 1 (Shift-Left Gate Triggered)." -ForegroundColor Red
            exit 1
        }
        Write-Host "[SUCCESS] Real SAST scan passed with zero blocking findings." -ForegroundColor Green
    } else {
        Write-Host "Executing stage script: semgrep scan --config security/semgrep/rules.yml app/"
        Start-Sleep -Milliseconds 400
        
        if ($FailOnSast) {
            Write-Host "[ERROR] SAST scan found high-severity vulnerabilities. Quality Gate failed!" -ForegroundColor Red
            Write-Host "Pipeline execution HALTED at Stage 1 (Shift-Left Gate Triggered)." -ForegroundColor Red
            exit 1
        }
        Write-Host "[SUCCESS] SAST scan completed successfully." -ForegroundColor Green
    }

    # -------------------------------------------------------------
    # Stage 2: Code Quality & Security Gate
    # -------------------------------------------------------------
    Write-StageHeader "2" "Code Quality & Security Gate" "SonarQube Scanner"

    if ($RealQualityGate) {
        Write-Host "Invoking live Quality Gate scan via ci/run-quality-gate.ps1 against target '$TargetDir'..." -ForegroundColor Yellow
        $qgScript = Join-Path $PSScriptRoot "run-quality-gate.ps1"

        & powershell -ExecutionPolicy Bypass -File "$qgScript" -TargetDir "$TargetDir"
        $qgExitCode = $LASTEXITCODE
        if ($qgExitCode -ne 0) {
            Write-Host ""
            Write-Host "[ERROR] Real SonarQube Quality Gate failed (exit code $qgExitCode)." -ForegroundColor Red
            Write-Host "Pipeline execution HALTED at Stage 2 (Quality Gate Triggered)." -ForegroundColor Red
            exit 1
        }
        Write-Host "[SUCCESS] Real SonarQube Quality Gate passed." -ForegroundColor Green
    } else {
        Write-Host "Executing stage script: sonar-scanner -Dsonar.qualitygate.wait=true"
        Start-Sleep -Milliseconds 400

        if ($FailOnQualityGate) {
            Write-Host "[ERROR] SonarQube Quality Gate conditions not met (Coverage/Hotspots). Build blocked!" -ForegroundColor Red
            Write-Host "Pipeline execution HALTED at Stage 2." -ForegroundColor Red
            exit 1
        }
        Write-Host "[SUCCESS] SonarQube quality gate completed successfully." -ForegroundColor Green
    }

    # -------------------------------------------------------------
    # Stage 3: Container Build
    # -------------------------------------------------------------
    Write-StageHeader "3" "Container Build & Packaging" "Docker Engine"

    if ($RealBuild) {
        Write-Host "Invoking live Docker build & push via ci/build-image.ps1..." -ForegroundColor Yellow
        $buildScript = Join-Path $PSScriptRoot "build-image.ps1"
        & powershell -ExecutionPolicy Bypass -File "$buildScript" -Tag "$commitSha"
        $buildExitCode = $LASTEXITCODE
        if ($buildExitCode -ne 0) {
            Write-Host "[ERROR] Real Docker build/push failed (exit code $buildExitCode)." -ForegroundColor Red
            Write-Host "Pipeline execution HALTED at Stage 3." -ForegroundColor Red
            exit 1
        }
        Write-Host "[SUCCESS] Real Docker build & push passed." -ForegroundColor Green
    } else {
        Write-Host "Executing stage script: docker build -t localhost:5000/target-app:$commitSha -f docker/Dockerfile ."
        Write-Host "Target Image: localhost:5000/target-app:$commitSha"
        Start-Sleep -Milliseconds 400

        if ($FailOnBuild) {
            Write-Host "[ERROR] Docker build failed. Packaging aborted!" -ForegroundColor Red
            Write-Host "Pipeline execution HALTED at Stage 3." -ForegroundColor Red
            exit 1
        }
        Write-Host "[SUCCESS] Docker build completed successfully." -ForegroundColor Green
    }

    # -------------------------------------------------------------
    # Stage 4: Orchestration & Deployment
    # -------------------------------------------------------------
    Write-StageHeader "4" "Orchestration & Staging Deployment" "Kubernetes (kubectl)"

    if ($RealDeploy) {
        Write-Host "Invoking live Kubernetes rollout via ci/deploy-k8s.ps1..." -ForegroundColor Yellow
        $deployScript = Join-Path $PSScriptRoot "deploy-k8s.ps1"
        & powershell -ExecutionPolicy Bypass -File "$deployScript" -Tag "$commitSha"
        $deployExitCode = $LASTEXITCODE
        if ($deployExitCode -ne 0) {
            Write-Host "[ERROR] Real Kubernetes deployment failed (exit code $deployExitCode)." -ForegroundColor Red
            Write-Host "Pipeline execution HALTED at Stage 4." -ForegroundColor Red
            exit 1
        }
        Write-Host "[SUCCESS] Real Kubernetes deployment verified." -ForegroundColor Green
    } else {
        Write-Host "Executing stage script: kubectl apply -f k8s/"
        Write-Host "Target Cluster: kind-devsecops-lab (namespace: devsecops-app)"
        Start-Sleep -Milliseconds 400
        Write-Host "[SUCCESS] Kubernetes deployment applied successfully." -ForegroundColor Green
    }

    Write-Host ""
    Write-Host "================================================================================" -ForegroundColor Green
    Write-Host "PIPELINE RUN STATUS: GREEN (ALL 4 STAGES COMPLETED IN ORDER)" -ForegroundColor Green
    Write-Host "================================================================================" -ForegroundColor Green
    exit 0
}

Run-Pipeline
