<#
.SYNOPSIS
    End-to-end Phase 7 verification script for ELK / OpenSearch SOC Dashboards.
.DESCRIPTION
    1. Ships live target-app pod logs into app-logs-*.
    2. Verifies wazuh-alerts-* and app-logs-* indices are populated.
    3. Verifies saved objects (index patterns, visualizations, searches, SOC dashboard).
    4. Runs live aggregation queries matching the 3 required SOC dashboard panels.
    5. Measures attack-to-indexed latency (seconds) by triggering a live event.
#>

[CmdletBinding()]
param (
    [string]$IndexerUrl = "https://127.0.0.1:9200",
    [string]$DashboardUrl = "https://127.0.0.1:8443",
    [string]$EnvFile = "monitoring/wazuh/.env",
    [string]$KindNode = "devsecops-lab-control-plane",
    [string]$NdjsonPath = "monitoring/elk/secops-soc-dashboards.ndjson"
)

$ErrorActionPreference = "Stop"

Write-Host "================================================================================" -ForegroundColor Cyan
Write-Host ">>> PHASE 7 LOG ANALYTICS & SOC DASHBOARDS VERIFICATION" -ForegroundColor Cyan
Write-Host "================================================================================" -ForegroundColor Cyan

# 1. Ship target-app Kubernetes pod logs into app-logs-*
Write-Host "[1/5] Shipping live Kubernetes target-app logs into app-logs-*..." -ForegroundColor Yellow
& python monitoring/elk/ship-app-logs.py
if ($LASTEXITCODE -ne 0) { throw "ship-app-logs.py failed." }

# 2–5. Verify indices, saved objects, panel aggregations, and live ingestion latency
$pyVerify = @'
import base64
import json
import ssl
import subprocess
import sys
import time
import urllib.request
from datetime import datetime, timezone

indexer = sys.argv[1].rstrip("/")
dash = sys.argv[2].rstrip("/")
env_file = sys.argv[3]
kind_node = sys.argv[4]
ndjson_path = sys.argv[5]

pw = [l.split("=", 1)[1].strip() for l in open(env_file, encoding="utf-8") if l.startswith("WAZUH_INDEXER_PASSWORD=")][0]
auth = base64.b64encode(f"admin:{pw}".encode()).decode()
ctx = ssl._create_unverified_context()

def req_json(url, method="GET", body=None):
    headers = {"Authorization": f"Basic {auth}", "osd-xsrf": "true", "Content-Type": "application/json"}
    data = json.dumps(body).encode() if body is not None else None
    r = urllib.request.Request(url, data=data, method=method, headers=headers)
    with urllib.request.urlopen(r, context=ctx, timeout=15) as resp:
        return json.loads(resp.read().decode("utf-8"))

# 2. Check indices
print("\n[2/5] Checking Elasticsearch/OpenSearch indices...")
idx_info = req_json(f"{indexer}/_cat/indices/wazuh-alerts-*,app-logs-*?format=json")
total_alerts = 0
total_app_logs = 0
for row in idx_info:
    cnt = int(row.get("docs.count", 0))
    print(f"  - {row['index']} | health={row['health']} | status={row['status']} | docs={cnt}")
    if row["index"].startswith("wazuh-alerts-"):
        total_alerts += cnt
    if row["index"].startswith("app-logs-"):
        total_app_logs += cnt
assert total_alerts > 0, "wazuh-alerts-* has 0 documents!"
assert total_app_logs > 0, "app-logs-* has 0 documents!"

# 3. Verify saved objects in OpenSearch Dashboards
print("\n[3/5] Verifying saved objects in Dashboard & NDJSON export...")
for obj_type, obj_id in [
    ("index-pattern", "secops-wazuh-alerts-pattern"),
    ("index-pattern", "secops-app-logs-pattern"),
    ("visualization", "secops-vis-total-alerts"),
    ("visualization", "secops-vis-volume-by-level"),
    ("visualization", "secops-vis-top-rules"),
    ("visualization", "secops-vis-auth-fail-table"),
    ("visualization", "secops-vis-mitre-tactics"),
    ("search", "secops-search-high-severity"),
    ("search", "secops-search-auth-failures"),
    ("dashboard", "secops-soc-overview-dashboard"),
]:
    o = req_json(f"{dash}/api/saved_objects/{obj_type}/{obj_id}")
    print(f"  - [OK] {obj_type}: {o['attributes'].get('title')}")
with open(ndjson_path, encoding="utf-8") as fh:
    ndjson_lines = [l for l in fh if l.strip()]
print(f"  - [OK] NDJSON export '{ndjson_path}' contains {len(ndjson_lines)} object line(s).")

# 4. Run live aggregations matching dashboard panels
print("\n[4/5] Running live dashboard panel aggregations on wazuh-alerts-*...")
agg = req_json(f"{indexer}/wazuh-alerts-*/_search", method="POST", body={
    "size": 0,
    "aggs": {
        "by_level": {"terms": {"field": "rule.level", "size": 10}},
        "top_rules": {"terms": {"field": "rule.description", "size": 10}},
        "auth_fail_ips": {
            "filter": {"terms": {"rule.groups": ["authentication_failed", "authentication_failures", "secops_auth"]}},
            "aggs": {
                "srcips": {
                    "terms": {"field": "data.srcip", "size": 10, "missing": "local/unknown"},
                    "aggs": {"agents": {"terms": {"field": "agent.name", "size": 5}}},
                }
            },
        },
    },
})
print("  Panel A — Alerts by Rule Level:")
for b in agg["aggregations"]["by_level"]["buckets"]:
    print(f"    Level {b['key']}: {b['doc_count']} alert(s)")
print("  Panel B — Top Rule Descriptions:")
for b in agg["aggregations"]["top_rules"]["buckets"][:5]:
    print(f"    ({b['doc_count']}x) {b['key']}")
print("  Panel C — Auth Failures by Source IP / Agent:")
for b in agg["aggregations"]["auth_fail_ips"]["srcips"]["buckets"]:
    hosts = ", ".join(f"{a['key']}({a['doc_count']})" for a in b["agents"]["buckets"])
    print(f"    IP {b['key']}: {b['doc_count']} failure(s) -> {hosts}")

# 5. Live attack-to-indexed latency probe
print("\n[5/5] Measuring live event-to-indexed latency...")
marker = f"ELK_PROBE_{int(time.time())}"
ts = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M:%S,%f")[:-3]
line = f'{ts} [INFO] [AUTH_FAILURE] user=elk-probe ip=198.51.100.77 details={marker} json={{"event":"AUTH_FAILURE","marker":"{marker}"}}\n'
t0 = time.monotonic()
subprocess.run(
    ["docker", "exec", "-i", kind_node, "sh", "-c", "cat >> /var/log/secops-target-app.log"],
    input=line,
    text=True,
    check=True,
)
latency = None
for _ in range(30):
    time.sleep(1.5)
    res = req_json(f"{indexer}/wazuh-alerts-*/_search", method="POST", body={
        "size": 1,
        "query": {"match_phrase": {"full_log": marker}},
    })
    if res["hits"]["total"]["value"] > 0:
        latency = round(time.monotonic() - t0, 2)
        break
assert latency is not None, "Probe event was not indexed in wazuh-alerts-* within 45s!"
print(f"  - [OK] Event '{marker}' visible in wazuh-alerts-* in {latency}s!")

print("\n================================================================================")
print("PHASE 7 SOC DASHBOARD VERIFICATION: PASS")
print(f"  SOC Dashboard URL : {dash}/app/dashboards#/view/secops-soc-overview-dashboard")
print(f"  Discover URL      : {dash}/app/data-explorer/discover")
print(f"  Alerts Indexed    : {total_alerts} | App Logs Indexed: {total_app_logs} | Latency: {latency}s")
print("================================================================================")
'@

$pyVerify | & python - $IndexerUrl $DashboardUrl $EnvFile $KindNode $NdjsonPath
if ($LASTEXITCODE -ne 0) {
    throw "Phase 7 verification failed."
}
