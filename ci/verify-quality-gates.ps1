# Demonstration and Verification Harness for Phase 4 SonarQube Quality Gate (Before / After).
$ErrorActionPreference = "Continue"

Write-Host "================================================================================" -ForegroundColor Magenta
Write-Host ">>> PHASE 4 QUALITY GATE - BEFORE / AFTER DEMONSTRATION HARNESS" -ForegroundColor Magenta
Write-Host "================================================================================" -ForegroundColor Magenta
Write-Host ""

$scriptPath = Join-Path $PSScriptRoot "simulate-pipeline.ps1"

# Scenario 1: Vulnerable Code (app/)
Write-Host ">>> RUNNING SCENARIO 1: Intentionally Vulnerable Application (Target: app/)" -ForegroundColor Yellow
& powershell -ExecutionPolicy Bypass -File $scriptPath -RealQualityGate -TargetDir "app"
$codeA = $LASTEXITCODE

# Scenario 2: Remediated Code (app_remediated/)
Write-Host ""
Write-Host ">>> RUNNING SCENARIO 2: Remediated Application (Target: app_remediated/)" -ForegroundColor Cyan
& powershell -ExecutionPolicy Bypass -File $scriptPath -RealQualityGate -TargetDir "app_remediated"
$codeB = $LASTEXITCODE

# Summary Verification Matrix
Write-Host ""
Write-Host "================================================================================" -ForegroundColor Magenta
Write-Host "PHASE 4 QUALITY GATE VERIFICATION SUMMARY" -ForegroundColor Magenta
Write-Host "================================================================================" -ForegroundColor Magenta
if ($codeA -ne 0) {
    Write-Host "Scenario 1 (Vulnerable Code) : Exit Code $codeA -> QUALITY GATE BLOCKED [PASS]" -ForegroundColor Green
} else {
    Write-Host "Scenario 1 (Vulnerable Code) : Exit Code $codeA -> FAILED TO BLOCK" -ForegroundColor Red
}

if ($codeB -eq 0) {
    Write-Host "Scenario 2 (Remediated Code) : Exit Code $codeB -> PIPELINE PASSED (GREEN) [PASS]" -ForegroundColor Green
} else {
    Write-Host "Scenario 2 (Remediated Code) : Exit Code $codeB -> QUALITY GATE FAILED" -ForegroundColor Red
}
Write-Host "================================================================================" -ForegroundColor Magenta

if ($codeA -ne 0 -and $codeB -eq 0) {
    Write-Host "[SUCCESS] Phase 4 SonarQube Quality Gate before/after verified!" -ForegroundColor Green
    exit 0
} else {
    Write-Host "[INFO] Review Scenario 2 findings/hotspots above if any condition blocked it." -ForegroundColor Yellow
    exit 1
}
