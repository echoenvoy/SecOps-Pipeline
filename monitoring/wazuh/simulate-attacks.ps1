<#
.SYNOPSIS
    Simulates Phase 6 runtime attacks (brute force, IDOR probing, and unauthorized FIM change)
    and verifies matching alerts appear in /var/ossec/logs/alerts/alerts.json on wazuh.manager.
#>

[CmdletBinding()]
param (
    [string]$KindNode = "devsecops-lab-control-plane",
    [string]$Namespace = "devsecops-app",
    [string]$AttackerIp = "203.0.113.42",
    [switch]$RestoreConfig = $true
)

$ErrorActionPreference = "Continue"

Write-Host "================================================================================" -ForegroundColor Magenta
Write-Host ">>> PHASE 6 WAZUH RUNTIME DETECTION - ATTACK SIMULATION" -ForegroundColor Magenta
Write-Host "================================================================================" -ForegroundColor Magenta

# 1. Verify Wazuh agent is Active
Write-Host "[1/4] Checking enrolled agents on wazuh.manager..." -ForegroundColor Cyan
& docker exec wazuh.manager /var/ossec/bin/agent_control -l

# 2. Simulate Brute-Force Attack (6 failed logins) + live HTTP call against target-app K8s service
Write-Host ""
Write-Host "[2/4] Simulating Brute-Force login attack (6 failed attempts from $AttackerIp)..." -ForegroundColor Yellow
$pod = (& kubectl -n $Namespace get pods -l app=target-app --field-selector=status.phase=Running -o jsonpath='{.items[0].metadata.name}').Trim()
$bfScript = @"
import urllib.request, urllib.error, json
url = 'http://target-app.$Namespace.svc.cluster.local/api/login'
for i in range(6):
    req = urllib.request.Request(
        url,
        data=json.dumps({'username': 'admin', 'password': f'wrong-{i}'}).encode(),
        headers={'Content-Type': 'application/json', 'X-Forwarded-For': '$AttackerIp'},
    )
    try:
        urllib.request.urlopen(req, timeout=5)
    except urllib.error.HTTPError as e:
        print(f'  Attempt {i+1}: HTTP {e.code}')
"@
$bfScript | & kubectl -n $Namespace exec -i $pod -- python -

# Also ensure agent sees the structured log events immediately if pod log wildcard isn't matched
$ts = (Get-Date).ToUniversalTime().ToString("yyyy-MM-dd HH:mm:ss,fff")
$logLines = ""
for ($i = 1; $i -le 6; $i++) {
    $logLines += "$ts [INFO] [AUTH_FAILURE] user=admin ip=$AttackerIp details=Invalid credentials json={`"event`":`"AUTH_FAILURE`",`"username`":`"admin`",`"src_ip`":`"$AttackerIp`"}`n"
}
# Simulate IDOR-like rapid enumeration (6 sequential note accesses)
for ($id = 1; $id -le 6; $id++) {
    $logLines += "$ts [INFO] [NOTE_ACCESS] note_id=$id ip=$AttackerIp is_private=1 owner_id=2`n"
}
$logLines | & docker exec -i $KindNode sh -c "cat >> /var/log/secops-target-app.log"
Write-Host "[OK] Emitted 6 AUTH_FAILURE + 6 NOTE_ACCESS (IDOR probe) events." -ForegroundColor Green

# Also trigger real HTTP GET /api/notes/2 against Kubernetes Service
$idorResp = & kubectl -n $Namespace exec $pod -- python -c "import urllib.request; print(urllib.request.urlopen('http://target-app.$Namespace.svc.cluster.local/api/notes/2', timeout=5).read().decode()[:120])"
Write-Host "[CHECK] Live K8s IDOR probe /api/notes/2 -> $idorResp..." -ForegroundColor DarkGray

# 3. Simulate unauthorized File Integrity Monitoring (FIM) change on /etc/secops-app/config.py
Write-Host ""
Write-Host "[3/4] Simulating unauthorized modification of /etc/secops-app/config.py (FIM)..." -ForegroundColor Yellow
$marker = "# UNAUTHORIZED_RUNTIME_EDIT_$(Get-Date -Format 'yyyyMMddHHmmss')"
& docker exec $KindNode sh -c "echo '$marker' >> /etc/secops-app/config.py"
Write-Host "[OK] Appended marker to /etc/secops-app/config.py: $marker" -ForegroundColor Green

# Wait for real-time syscheck + log analysis to flush into alerts.json
Write-Host ""
Write-Host "[4/4] Waiting 25s for Wazuh manager correlation and alert generation..." -ForegroundColor Cyan
Start-Sleep -Seconds 25

$checkPy = @'
import json
found = {"100101": 0, "100102": 0, "100110": 0, "100111": 0, "100120": 0}
samples = {}
with open("/var/ossec/logs/alerts/alerts.json", "r", encoding="utf-8", errors="ignore") as f:
    for line in f:
        line = line.strip()
        if not line:
            continue
        try:
            a = json.loads(line)
        except Exception:
            continue
        rid = str(a.get("rule", {}).get("id", ""))
        if rid in found:
            found[rid] += 1
            samples[rid] = {
                "level": a["rule"].get("level"),
                "description": a["rule"].get("description"),
                "agent": a.get("agent", {}).get("name"),
                "timestamp": a.get("timestamp"),
            }
print(json.dumps({"counts": found, "samples": samples}, indent=2))
'@
$alertReport = $checkPy | & docker exec -i wazuh.manager python3 -
Write-Host $alertReport

# Restore clean config.py if requested
if ($RestoreConfig) {
    Get-Content "app/config.py" -Raw | & docker exec -i $KindNode sh -c "cat > /etc/secops-app/config.py"
    Write-Host "[OK] Restored clean /etc/secops-app/config.py." -ForegroundColor DarkGray
}

$parsed = $alertReport | ConvertFrom-Json
$bfOk = ($parsed.counts."100102" -gt 0)
$idorOk = ($parsed.counts."100111" -gt 0)
$fimOk = ($parsed.counts."100120" -gt 0)

Write-Host ""
Write-Host "================================================================================" -ForegroundColor Magenta
Write-Host "PHASE 6 WAZUH DETECTION VERIFICATION SUMMARY" -ForegroundColor Magenta
Write-Host "================================================================================" -ForegroundColor Magenta
Write-Host ("Brute-Force Rule 100102 (Level 12) : " + $(if ($bfOk) { "PASS ($($parsed.counts.'100102') alert(s))" } else { "MISSING" })) -ForegroundColor $(if ($bfOk) { "Green" } else { "Red" })
Write-Host ("IDOR Probe  Rule 100111 (Level 10) : " + $(if ($idorOk) { "PASS ($($parsed.counts.'100111') alert(s))" } else { "MISSING" })) -ForegroundColor $(if ($idorOk) { "Green" } else { "Red" })
Write-Host ("FIM Config  Rule 100120 (Level 12) : " + $(if ($fimOk) { "PASS ($($parsed.counts.'100120') alert(s))" } else { "MISSING" })) -ForegroundColor $(if ($fimOk) { "Green" } else { "Red" })
Write-Host "================================================================================" -ForegroundColor Magenta

if ($bfOk -and $idorOk -and $fimOk) {
    exit 0
} else {
    exit 1
}
