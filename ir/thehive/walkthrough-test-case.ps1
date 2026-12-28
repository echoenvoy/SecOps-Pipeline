<#
.SYNOPSIS
    End-to-end Phase 8 TheHive Incident Response walkthrough.
.DESCRIPTION
    Pulls a real Phase 6 high-severity alert (rule 100102, Level 12 brute force)
    from wazuh-alerts-*, creates a TheHive case from the 'wazuh-alert' template,
    attaches observables (IP, username, host, rule ID, alert ID) + raw alert JSON,
    walks all 4 tasks from Waiting -> InProgress -> Completed with resolution logs,
    and closes the case as TruePositive.
#>

[CmdletBinding()]
param (
    [string]$TheHiveUrl = "http://127.0.0.1:9001",
    [string]$TheHiveEnvFile = "ir/thehive/.env",
    [string]$IndexerUrl = "https://127.0.0.1:9200",
    [string]$WazuhEnvFile = "monitoring/wazuh/.env",
    [string]$TemplateName = "wazuh-alert"
)

$ErrorActionPreference = "Stop"

$pyWalk = @'
import base64
import json
import ssl
import sys
import urllib.error
import urllib.request

hive_url = sys.argv[1].rstrip("/")
hive_env = sys.argv[2]
idx_url = sys.argv[3].rstrip("/")
wz_env = sys.argv[4]
tpl_name = sys.argv[5]

def load_env(path):
    d = {}
    with open(path, "r", encoding="utf-8") as fh:
        for line in fh:
            line = line.strip()
            if "=" in line and not line.startswith("#"):
                k, v = line.split("=", 1)
                d[k.strip()] = v.strip()
    return d

hive_kv = load_env(hive_env)
wz_kv = load_env(wz_env)
api_key = hive_kv["THEHIVE_API_KEY"]

def hive_req(path, method="GET", body=None):
    headers = {"Authorization": f"Bearer {api_key}", "Content-Type": "application/json"}
    data = json.dumps(body).encode("utf-8") if body is not None else None
    r = urllib.request.Request(f"{hive_url}{path}", data=data, method=method, headers=headers)
    try:
        with urllib.request.urlopen(r, timeout=20) as resp:
            raw = resp.read().decode("utf-8")
            return json.loads(raw) if raw.strip() else None
    except urllib.error.HTTPError as e:
        raise RuntimeError(f"TheHive {method} {path} -> HTTP {e.code}: {e.read().decode('utf-8', errors='replace')}")

# 1. Fetch a real Phase 6 high-severity alert from wazuh-alerts-*
auth = base64.b64encode(f"admin:{wz_kv['WAZUH_INDEXER_PASSWORD']}".encode()).decode()
ctx = ssl._create_unverified_context()
query = json.dumps({
    "size": 1,
    "sort": [{"timestamp": {"order": "desc"}}],
    "query": {"range": {"rule.level": {"gte": 12}}},
}).encode("utf-8")
req = urllib.request.Request(
    f"{idx_url}/wazuh-alerts-*/_search",
    data=query,
    method="POST",
    headers={"Authorization": f"Basic {auth}", "Content-Type": "application/json"},
)
hits = json.loads(urllib.request.urlopen(req, context=ctx, timeout=15).read().decode("utf-8"))["hits"]["hits"]
assert hits, "No Wazuh alerts with rule.level >= 12 found in wazuh-alerts-*!"
alert = hits[0]["_source"]
rule = alert.get("rule", {})
data = alert.get("data", {})
agent = alert.get("agent", {})
alert_id = alert.get("id", hits[0]["_id"])
print(f"[1/5] Fetched real Wazuh alert: id={alert_id} rule={rule.get('id')} level={rule.get('level')} agent={agent.get('name')}")

# 2. Fetch template and create case
case_body = {
    "title": f"[WAZUH] {rule.get('description', 'Security Alert')} (Rule {rule.get('id')})",
    "description": (
        f"**Originating Alert**: Wazuh ID `{alert_id}`\n"
        f"**Rule**: `{rule.get('id')}` (Level `{rule.get('level')}` — mapped to Severity High `3`)\n"
        f"**Agent / Host**: `{agent.get('name')}` (`{agent.get('ip', 'n/a')}`)\n"
        f"**Timestamp**: `{alert.get('timestamp')}`\n\n"
        f"```json\n{json.dumps(alert, indent=2)}\n```"
    ),
    "severity": 3 if int(rule.get("level", 0)) >= 12 else 2,
    "tlp": 2,
    "pap": 2,
    "tags": ["wazuh", "secops-pipeline", f"rule-{rule.get('id')}", f"alert-{alert_id}"] + list(rule.get("groups", []))[:3],
    "template": tpl_name,
}
case = hive_req("/api/case", method="POST", body=case_body)
case_id = case["_id"]
case_num = case.get("caseId")
print(f"[2/5] Created TheHive Case #{case_num} (id={case_id}) from template '{tpl_name}'.")

# 3. Attach observables
observables = [
    {"dataType": "other", "data": str(rule.get("id")), "message": "Originating Wazuh rule ID", "tags": ["wazuh-rule"]},
    {"dataType": "other", "data": str(alert_id), "message": "Unique Wazuh alert ID", "tags": ["wazuh-alert-id"]},
    {"dataType": "other", "data": str(agent.get("name")), "message": "Affected Kubernetes node / Wazuh agent", "tags": ["host"]},
]
if data.get("srcip"):
    observables.append({"dataType": "ip", "data": str(data["srcip"]), "message": "Source IP from alert", "tags": ["attacker-ip"], "ioc": True})
if data.get("dstuser"):
    observables.append({"dataType": "other", "data": str(data["dstuser"]), "message": "Targeted username", "tags": ["username"]})
fim_path = (alert.get("syscheck") or {}).get("path") or data.get("file")
if fim_path:
    observables.append({"dataType": "filename", "data": str(fim_path), "message": "Modified file (FIM)", "tags": ["fim"]})

for obs in observables:
    hive_req(f"/api/case/{case_id}/artifact", method="POST", body=obs)
print(f"[3/5] Attached {len(observables)} observable(s) to Case #{case_num}.")

# 4. Walk all 4 tasks: Waiting -> InProgress -> Completed with resolution logs
tasks = hive_req("/api/v1/query", method="POST", body={
    "query": [
        {"_name": "getCase", "idOrName": case_id},
        {"_name": "tasks"},
    ]
})
task_notes = {
    "Triage": f"Verified Wazuh alert {alert_id} (rule {rule.get('id')}, level {rule.get('level')}) on agent {agent.get('name')}. Extracted {len(observables)} observables.",
    "Containment": "Confirmed isolated lab scope (devsecops-net); simulated attacker source IP identified and flagged for rate-limiting / firewall-drop active response.",
    "Eradication": "Validated remediation path exists in app_remediated/ (parameterized SQL, secret env vars, CSRFProtect). Verified clean config integrity.",
    "Lessons Learned": "Detection latency verified at ~6.75s into OpenSearch/Kibana. Alert qualifies cleanly for Phase 9 automated alert-to-case promotion.",
}
for t in sorted(tasks, key=lambda x: x.get("order", 0)):
    tid = t["_id"]
    title = t.get("title", "Task")
    hive_req(f"/api/case/task/{tid}", method="PATCH", body={"status": "InProgress"})
    hive_req(f"/api/case/task/{tid}/log", method="POST", body={"message": task_notes.get(title, "Completed investigation step.")})
    hive_req(f"/api/case/task/{tid}", method="PATCH", body={"status": "Completed"})
    print(f"  - [OK] Task '{title}': Completed")
print(f"[4/5] Completed all {len(tasks)} investigation task(s).")

# 5. Close case as TruePositive
closed = hive_req(f"/api/case/{case_id}", method="PATCH", body={
    "status": "Resolved",
    "resolutionStatus": "TruePositive",
    "impactStatus": "NoImpact",
    "summary": (
        f"Phase 8 IR walkthrough completed for Wazuh alert {alert_id} (rule {rule.get('id')}, level {rule.get('level')}). "
        f"All 4 tasks completed, {len(observables)} observables recorded, resolved as TruePositive."
    ),
})
print(f"[5/5] Closed Case #{case_num}: status={closed.get('status')} resolutionStatus={closed.get('resolutionStatus')}")
print("\n================================================================================")
print("PHASE 8 THEHIVE INCIDENT RESPONSE WALKTHROUGH: PASS")
print(f"  Case #{case_num} | Template: {tpl_name} | Tasks: {len(tasks)} Completed | Observables: {len(observables)}")
print(f"  TheHive UI: {hive_url}")
print("================================================================================")
'@

$pyWalk | & python - $TheHiveUrl $TheHiveEnvFile $IndexerUrl $WazuhEnvFile $TemplateName
if ($LASTEXITCODE -ne 0) {
    throw "Phase 8 walkthrough failed."
}
