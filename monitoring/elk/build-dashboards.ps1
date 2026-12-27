<#
.SYNOPSIS
    Builds and imports SecOps-Pipeline SOC index patterns, saved searches,
    visualizations, and dashboard into Wazuh Dashboard (OpenSearch Dashboards / Kibana),
    then exports them to monitoring/elk/secops-soc-dashboards.ndjson for reproducibility.
#>

[CmdletBinding()]
param (
    [string]$DashboardUrl = "https://127.0.0.1:8443",
    [string]$EnvFile = "monitoring/wazuh/.env",
    [string]$NdjsonOut = "monitoring/elk/secops-soc-dashboards.ndjson"
)

$ErrorActionPreference = "Stop"

$pyScript = @'
import base64
import json
import os
import ssl
import sys
import urllib.request

dash_url = sys.argv[1].rstrip("/")
env_file = sys.argv[2]
ndjson_out = sys.argv[3]

pw = None
with open(env_file, "r", encoding="utf-8") as fh:
    for line in fh:
        if line.startswith("WAZUH_INDEXER_PASSWORD="):
            pw = line.split("=", 1)[1].strip()
            break
if not pw:
    raise RuntimeError(f"WAZUH_INDEXER_PASSWORD not found in {env_file}")

auth = base64.b64encode(f"admin:{pw}".encode()).decode()
ctx = ssl._create_unverified_context()

def api_req(path, method="GET", data=None, content_type="application/json"):
    headers = {
        "Authorization": f"Basic {auth}",
        "osd-xsrf": "true",
    }
    if content_type:
        headers["Content-Type"] = content_type
    req = urllib.request.Request(f"{dash_url}{path}", data=data, method=method, headers=headers)
    with urllib.request.urlopen(req, context=ctx, timeout=20) as r:
        return r.read().decode("utf-8")

# ------------------------------------------------------------------
# Saved Objects matching OpenSearch Dashboards 2.13 / Kibana NDJSON
# ------------------------------------------------------------------
objects = [
    # 1. Index pattern: wazuh-alerts-*
    {
        "id": "secops-wazuh-alerts-pattern",
        "type": "index-pattern",
        "attributes": {
            "title": "wazuh-alerts-*",
            "timeFieldName": "timestamp",
        },
        "references": [],
    },
    # 2. Index pattern: app-logs-*
    {
        "id": "secops-app-logs-pattern",
        "type": "index-pattern",
        "attributes": {
            "title": "app-logs-*",
            "timeFieldName": "@timestamp",
        },
        "references": [],
    },
    # 3. Saved Search: High-Severity Alerts (rule.level >= 10)
    {
        "id": "secops-search-high-severity",
        "type": "search",
        "attributes": {
            "title": "SecOps — High-Severity Alerts (level >= 10)",
            "description": "Filtered view of critical/high Wazuh alerts (brute force, IDOR, SQLi, FIM).",
            "columns": ["rule.level", "rule.id", "rule.description", "agent.name", "data.srcip"],
            "sort": [["timestamp", "desc"]],
            "kibanaSavedObjectMeta": {
                "searchSourceJSON": json.dumps({
                    "query": {"language": "kuery", "query": "rule.level >= 10"},
                    "filter": [],
                    "indexRefName": "kibanaSavedObjectMeta.searchSourceJSON.index",
                })
            },
        },
        "references": [
            {
                "id": "secops-wazuh-alerts-pattern",
                "name": "kibanaSavedObjectMeta.searchSourceJSON.index",
                "type": "index-pattern",
            }
        ],
    },
    # 4. Saved Search: Authentication Failures
    {
        "id": "secops-search-auth-failures",
        "type": "search",
        "attributes": {
            "title": "SecOps — Authentication Failures",
            "description": "All failed login events from target-app and monitored nodes.",
            "columns": ["rule.id", "rule.level", "data.dstuser", "data.srcip", "agent.name", "rule.description"],
            "sort": [["timestamp", "desc"]],
            "kibanaSavedObjectMeta": {
                "searchSourceJSON": json.dumps({
                    "query": {"language": "kuery", "query": "rule.groups: (authentication_failed or authentication_failures or secops_auth)"},
                    "filter": [],
                    "indexRefName": "kibanaSavedObjectMeta.searchSourceJSON.index",
                })
            },
        },
        "references": [
            {
                "id": "secops-wazuh-alerts-pattern",
                "name": "kibanaSavedObjectMeta.searchSourceJSON.index",
                "type": "index-pattern",
            }
        ],
    },
    # 5. Visualization 1: Total Alerts KPI metric
    {
        "id": "secops-vis-total-alerts",
        "type": "visualization",
        "attributes": {
            "title": "SecOps — Total Security Alerts",
            "visState": json.dumps({
                "title": "SecOps — Total Security Alerts",
                "type": "metric",
                "params": {
                    "addTooltip": True,
                    "addLegend": False,
                    "type": "metric",
                    "metric": {
                        "percentageMode": False,
                        "useRanges": False,
                        "colorSchema": "Green to Red",
                        "metricColorMode": "None",
                        "colorsRange": [{"from": 0, "to": 10000}],
                        "labels": {"show": True},
                        "invertColors": False,
                        "style": {"bgFill": "#000", "bgColor": False, "labelColor": False, "subText": "", "fontSize": 56},
                    },
                },
                "aggs": [{"id": "1", "enabled": True, "type": "count", "schema": "metric", "params": {"customLabel": "Alerts"}}],
            }),
            "uiStateJSON": "{}",
            "description": "Total count of Wazuh alerts indexed in wazuh-alerts-*.",
            "kibanaSavedObjectMeta": {
                "searchSourceJSON": json.dumps({
                    "query": {"language": "kuery", "query": ""},
                    "filter": [],
                    "indexRefName": "kibanaSavedObjectMeta.searchSourceJSON.index",
                })
            },
        },
        "references": [
            {
                "id": "secops-wazuh-alerts-pattern",
                "name": "kibanaSavedObjectMeta.searchSourceJSON.index",
                "type": "index-pattern",
            }
        ],
    },
    # 6. Visualization 2: Alert Volume Over Time Split by Rule Level
    {
        "id": "secops-vis-volume-by-level",
        "type": "visualization",
        "attributes": {
            "title": "SecOps — Alert Volume Over Time by Rule Level",
            "visState": json.dumps({
                "title": "SecOps — Alert Volume Over Time by Rule Level",
                "type": "histogram",
                "params": {
                    "type": "histogram",
                    "grid": {"categoryLines": False},
                    "categoryAxes": [{"id": "CategoryAxis-1", "type": "category", "position": "bottom", "show": True, "style": {}, "scale": {"type": "linear"}, "labels": {"show": True, "truncate": 100}, "title": {}}],
                    "valueAxes": [{"id": "ValueAxis-1", "name": "LeftAxis-1", "type": "value", "position": "left", "show": True, "style": {}, "scale": {"type": "linear", "mode": "normal"}, "labels": {"show": True, "rotate": 0, "filter": False, "truncate": 100}, "title": {"text": "Alerts"}}],
                    "seriesParams": [{"show": True, "type": "histogram", "mode": "stacked", "data": {"label": "Count", "id": "1"}, "valueAxis": "ValueAxis-1", "drawLinesBetweenPoints": True, "showCircles": True}],
                    "addTooltip": True,
                    "addLegend": True,
                    "legendPosition": "right",
                    "times": [],
                    "addTimeMarker": False,
                },
                "aggs": [
                    {"id": "1", "enabled": True, "type": "count", "schema": "metric", "params": {}},
                    {"id": "2", "enabled": True, "type": "date_histogram", "schema": "segment", "params": {"field": "timestamp", "useNormalizedOpenSearchInterval": True, "scaleMetricValues": False, "interval": "auto", "drop_partials": False, "min_doc_count": 1, "extended_bounds": {}}},
                    {"id": "3", "enabled": True, "type": "terms", "schema": "group", "params": {"field": "rule.level", "orderBy": "1", "order": "desc", "size": 10, "otherBucket": True, "otherBucketLabel": "Other", "missingBucket": False, "missingBucketLabel": "Missing", "customLabel": "Rule Level"}},
                ],
            }),
            "uiStateJSON": "{}",
            "description": "Stacked histogram of alert volume over time segmented by Wazuh rule severity level.",
            "kibanaSavedObjectMeta": {
                "searchSourceJSON": json.dumps({
                    "query": {"language": "kuery", "query": ""},
                    "filter": [],
                    "indexRefName": "kibanaSavedObjectMeta.searchSourceJSON.index",
                })
            },
        },
        "references": [
            {
                "id": "secops-wazuh-alerts-pattern",
                "name": "kibanaSavedObjectMeta.searchSourceJSON.index",
                "type": "index-pattern",
            }
        ],
    },
    # 7. Visualization 3: Top 10 Rule IDs & Descriptions
    {
        "id": "secops-vis-top-rules",
        "type": "visualization",
        "attributes": {
            "title": "SecOps — Top 10 Rule IDs & Descriptions",
            "visState": json.dumps({
                "title": "SecOps — Top 10 Rule IDs & Descriptions",
                "type": "horizontal_bar",
                "params": {
                    "type": "histogram",
                    "grid": {"categoryLines": False},
                    "categoryAxes": [{"id": "CategoryAxis-1", "type": "category", "position": "left", "show": True, "style": {}, "scale": {"type": "linear"}, "labels": {"show": True, "rotate": 0, "filter": False, "truncate": 200}, "title": {}}],
                    "valueAxes": [{"id": "ValueAxis-1", "name": "LeftAxis-1", "type": "value", "position": "bottom", "show": True, "style": {}, "scale": {"type": "linear", "mode": "normal"}, "labels": {"show": True, "rotate": 75, "filter": True, "truncate": 100}, "title": {"text": "Count"}}],
                    "seriesParams": [{"show": True, "type": "histogram", "mode": "normal", "data": {"label": "Count", "id": "1"}, "valueAxis": "ValueAxis-1", "drawLinesBetweenPoints": True, "showCircles": True}],
                    "addTooltip": True,
                    "addLegend": False,
                    "legendPosition": "right",
                    "times": [],
                    "addTimeMarker": False,
                },
                "aggs": [
                    {"id": "1", "enabled": True, "type": "count", "schema": "metric", "params": {}},
                    {"id": "2", "enabled": True, "type": "terms", "schema": "segment", "params": {"field": "rule.description", "orderBy": "1", "order": "desc", "size": 10, "otherBucket": False, "missingBucket": False, "customLabel": "Rule Description"}},
                ],
            }),
            "uiStateJSON": "{}",
            "description": "Top 10 most frequently triggered Wazuh rule descriptions.",
            "kibanaSavedObjectMeta": {
                "searchSourceJSON": json.dumps({
                    "query": {"language": "kuery", "query": ""},
                    "filter": [],
                    "indexRefName": "kibanaSavedObjectMeta.searchSourceJSON.index",
                })
            },
        },
        "references": [
            {
                "id": "secops-wazuh-alerts-pattern",
                "name": "kibanaSavedObjectMeta.searchSourceJSON.index",
                "type": "index-pattern",
            }
        ],
    },
    # 8. Visualization 4: Source IP / Affected Host Table for Auth Failures
    {
        "id": "secops-vis-auth-fail-table",
        "type": "visualization",
        "attributes": {
            "title": "SecOps — Auth Failures by Source IP & Agent",
            "visState": json.dumps({
                "title": "SecOps — Auth Failures by Source IP & Agent",
                "type": "table",
                "params": {
                    "perPage": 10,
                    "showPartialRows": False,
                    "showMetricsAtAllLevels": False,
                    "sort": {"columnIndex": None, "direction": None},
                    "showTotal": True,
                    "totalFunc": "sum",
                },
                "aggs": [
                    {"id": "1", "enabled": True, "type": "count", "schema": "metric", "params": {"customLabel": "Failures"}},
                    {"id": "2", "enabled": True, "type": "terms", "schema": "bucket", "params": {"field": "data.srcip", "orderBy": "1", "order": "desc", "size": 15, "missingBucket": True, "missingBucketLabel": "local/unknown", "customLabel": "Source IP"}},
                    {"id": "3", "enabled": True, "type": "terms", "schema": "bucket", "params": {"field": "agent.name", "orderBy": "1", "order": "desc", "size": 10, "customLabel": "Affected Host / Agent"}},
                    {"id": "4", "enabled": True, "type": "terms", "schema": "bucket", "params": {"field": "data.dstuser", "orderBy": "1", "order": "desc", "size": 10, "missingBucket": True, "missingBucketLabel": "n/a", "customLabel": "Target User"}},
                ],
            }),
            "uiStateJSON": "{}",
            "description": "Breakdown of authentication failures by source IP, affected host/agent, and target username.",
            "kibanaSavedObjectMeta": {
                "searchSourceJSON": json.dumps({
                    "query": {"language": "kuery", "query": "rule.groups: (authentication_failed or authentication_failures or secops_auth)"},
                    "filter": [],
                    "indexRefName": "kibanaSavedObjectMeta.searchSourceJSON.index",
                })
            },
        },
        "references": [
            {
                "id": "secops-wazuh-alerts-pattern",
                "name": "kibanaSavedObjectMeta.searchSourceJSON.index",
                "type": "index-pattern",
            }
        ],
    },
    # 9. Visualization 5: MITRE ATT&CK Tactics Donut
    {
        "id": "secops-vis-mitre-tactics",
        "type": "visualization",
        "attributes": {
            "title": "SecOps — MITRE ATT&CK Tactics Distribution",
            "visState": json.dumps({
                "title": "SecOps — MITRE ATT&CK Tactics Distribution",
                "type": "pie",
                "params": {
                    "type": "pie",
                    "addTooltip": True,
                    "addLegend": True,
                    "legendPosition": "right",
                    "isDonut": True,
                    "labels": {"show": True, "values": True, "last_level": True, "truncate": 100},
                },
                "aggs": [
                    {"id": "1", "enabled": True, "type": "count", "schema": "metric", "params": {}},
                    {"id": "2", "enabled": True, "type": "terms", "schema": "segment", "params": {"field": "rule.mitre.tactic", "orderBy": "1", "order": "desc", "size": 10, "customLabel": "MITRE Tactic"}},
                ],
            }),
            "uiStateJSON": "{}",
            "description": "Distribution of triggered alerts grouped by MITRE ATT&CK tactic.",
            "kibanaSavedObjectMeta": {
                "searchSourceJSON": json.dumps({
                    "query": {"language": "kuery", "query": ""},
                    "filter": [],
                    "indexRefName": "kibanaSavedObjectMeta.searchSourceJSON.index",
                })
            },
        },
        "references": [
            {
                "id": "secops-wazuh-alerts-pattern",
                "name": "kibanaSavedObjectMeta.searchSourceJSON.index",
                "type": "index-pattern",
            }
        ],
    },
    # 10. Dashboard combining all panels
    {
        "id": "secops-soc-overview-dashboard",
        "type": "dashboard",
        "attributes": {
            "title": "SecOps-Pipeline — SOC Overview Dashboard",
            "description": "Unified SOC monitoring dashboard covering alert volume by severity, top rules, auth failures by IP/host, MITRE tactics, and high-severity events.",
            "hits": 0,
            "timeRestore": True,
            "timeTo": "now",
            "timeFrom": "now-7d",
            "optionsJSON": json.dumps({"useMargins": True, "hidePanelTitles": False}),
            "panelsJSON": json.dumps([
                {"version": "2.13.0", "gridData": {"x": 0, "y": 0, "w": 12, "h": 12, "i": "1"}, "panelIndex": "1", "embeddableConfig": {}, "panelRefName": "panel_0"},
                {"version": "2.13.0", "gridData": {"x": 12, "y": 0, "w": 36, "h": 12, "i": "2"}, "panelIndex": "2", "embeddableConfig": {}, "panelRefName": "panel_1"},
                {"version": "2.13.0", "gridData": {"x": 0, "y": 12, "w": 24, "h": 14, "i": "3"}, "panelIndex": "3", "embeddableConfig": {}, "panelRefName": "panel_2"},
                {"version": "2.13.0", "gridData": {"x": 24, "y": 12, "w": 24, "h": 14, "i": "4"}, "panelIndex": "4", "embeddableConfig": {}, "panelRefName": "panel_3"},
                {"version": "2.13.0", "gridData": {"x": 0, "y": 26, "w": 24, "h": 14, "i": "5"}, "panelIndex": "5", "embeddableConfig": {}, "panelRefName": "panel_4"},
                {"version": "2.13.0", "gridData": {"x": 24, "y": 26, "w": 24, "h": 14, "i": "6"}, "panelIndex": "6", "embeddableConfig": {}, "panelRefName": "panel_5"},
            ]),
            "kibanaSavedObjectMeta": {
                "searchSourceJSON": json.dumps({"query": {"language": "kuery", "query": ""}, "filter": []})
            },
        },
        "references": [
            {"id": "secops-vis-total-alerts", "name": "panel_0", "type": "visualization"},
            {"id": "secops-vis-volume-by-level", "name": "panel_1", "type": "visualization"},
            {"id": "secops-vis-top-rules", "name": "panel_2", "type": "visualization"},
            {"id": "secops-vis-mitre-tactics", "name": "panel_3", "type": "visualization"},
            {"id": "secops-vis-auth-fail-table", "name": "panel_4", "type": "visualization"},
            {"id": "secops-search-high-severity", "name": "panel_5", "type": "search"},
        ],
    },
]

# Build multipart/form-data NDJSON upload for /api/saved_objects/_import?overwrite=true
ndjson_bytes = ("\n".join(json.dumps(o) for o in objects) + "\n").encode("utf-8")
boundary = "----SecOpsBoundary7MA4YWxkTrZu0gW"
body = (
    f"--{boundary}\r\n"
    f'Content-Disposition: form-data; name="file"; filename="secops-soc-dashboards.ndjson"\r\n'
    f"Content-Type: application/x-ndjson\r\n\r\n"
).encode("utf-8") + ndjson_bytes + f"\r\n--{boundary}--\r\n".encode("utf-8")

imp_resp = json.loads(api_req(
    "/api/saved_objects/_import?overwrite=true",
    method="POST",
    data=body,
    content_type=f"multipart/form-data; boundary={boundary}",
))
print(f"[IMPORT] success={imp_resp.get('success')} count={imp_resp.get('successCount')} errors={imp_resp.get('errors')}")
if not imp_resp.get("success"):
    raise RuntimeError(f"Saved objects import failed: {imp_resp}")

# Export canonical NDJSON directly from OpenSearch Dashboards for version control
export_payload = json.dumps({
    "objects": [{"type": o["type"], "id": o["id"]} for o in objects],
    "includeReferencesDeep": True,
}).encode("utf-8")
exported = api_req("/api/saved_objects/_export", method="POST", data=export_payload)
with open(ndjson_out, "w", encoding="utf-8", newline="\n") as fh:
    fh.write(exported)
print(f"[EXPORT] Wrote {len(exported.strip().splitlines())} NDJSON line(s) to '{ndjson_out}'.")
print(f"[URL] SOC Dashboard : {dash_url}/app/dashboards#/view/secops-soc-overview-dashboard")
print(f"[URL] Discover      : {dash_url}/app/data-explorer/discover")
'@

$pyScript | & python - $DashboardUrl $EnvFile $NdjsonOut
if ($LASTEXITCODE -ne 0) {
    throw "Failed to build/export SOC dashboards."
}
