"""
Automated Wazuh/OpenSearch -> TheHive 4 Alert-to-Case Connector
Ref: Specification Document (Appendix B, Section 5.4), Implementation Plan (Phase 9), Issue #13
"""
import argparse
import base64
import json
import os
import ssl
import sys
import time
import urllib.error
import urllib.request
from datetime import datetime, timezone

DEFAULT_INDEXER_URL = os.environ.get("INDEXER_URL", "https://127.0.0.1:9200")
DEFAULT_THEHIVE_URL = os.environ.get("THEHIVE_URL", "http://127.0.0.1:9001")
DEFAULT_WAZUH_ENV = os.environ.get("WAZUH_ENV_FILE", "monitoring/wazuh/.env")
DEFAULT_THEHIVE_ENV = os.environ.get("THEHIVE_ENV_FILE", "ir/thehive/.env")
DEFAULT_STATE_FILE = os.environ.get("CONNECTOR_STATE_FILE", "ir/thehive/connector/state.json")

RULE_LEVEL_THRESHOLD = int(os.environ.get("RULE_LEVEL_THRESHOLD", "12"))
CRITICAL_RULE_IDS = [
    r.strip()
    for r in os.environ.get("CRITICAL_RULE_IDS", "100102,100103,100111,100120").split(",")
    if r.strip()
]
CASE_TEMPLATE = os.environ.get("THEHIVE_CASE_TEMPLATE", "wazuh-alert")


def load_env_file(path: str) -> dict[str, str]:
    data: dict[str, str] = {}
    if not os.path.exists(path):
        return data
    with open(path, "r", encoding="utf-8") as fh:
        for line in fh:
            line = line.strip()
            if line and not line.startswith("#") and "=" in line:
                k, v = line.split("=", 1)
                data[k.strip()] = v.strip()
    return data


def map_level_to_severity(rule_level: int) -> int:
    """Maps Wazuh rule level to TheHive severity (1=Low, 2=Medium, 3=High)."""
    if rule_level >= 12:
        return 3
    if rule_level >= 7:
        return 2
    return 1


def load_state(path: str) -> set[str]:
    if not os.path.exists(path):
        return set()
    try:
        with open(path, "r", encoding="utf-8") as fh:
            payload = json.load(fh)
        return set(payload.get("processed_alert_ids", []))
    except Exception:
        return set()


def save_state(path: str, seen_ids: set[str]) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as fh:
        json.dump(
            {
                "updated_at": datetime.now(timezone.utc).isoformat(),
                "processed_count": len(seen_ids),
                "processed_alert_ids": sorted(seen_ids),
            },
            fh,
            indent=2,
        )


def poll_wazuh_alerts(indexer_url: str, indexer_pass: str, size: int = 50) -> list[dict]:
    """Queries wazuh-alerts-* for high-severity alerts or critical SecOps rule IDs."""
    auth = base64.b64encode(f"admin:{indexer_pass}".encode("utf-8")).decode("utf-8")
    ctx = ssl._create_unverified_context()
    query = {
        "size": size,
        "sort": [{"timestamp": {"order": "desc"}}],
        "query": {
            "bool": {
                "should": [
                    {"range": {"rule.level": {"gte": RULE_LEVEL_THRESHOLD}}},
                    {"terms": {"rule.id": CRITICAL_RULE_IDS}},
                ],
                "minimum_should_match": 1,
            }
        },
    }
    req = urllib.request.Request(
        f"{indexer_url.rstrip('/')}/wazuh-alerts-*/_search",
        data=json.dumps(query).encode("utf-8"),
        method="POST",
        headers={"Authorization": f"Basic {auth}", "Content-Type": "application/json"},
    )
    with urllib.request.urlopen(req, context=ctx, timeout=15) as resp:
        return json.loads(resp.read().decode("utf-8")).get("hits", {}).get("hits", [])


def hive_request(thehive_url: str, api_key: str, path: str, method: str = "GET", body: dict | None = None):
    headers = {"Authorization": f"Bearer {api_key}", "Content-Type": "application/json"}
    data = json.dumps(body).encode("utf-8") if body is not None else None
    req = urllib.request.Request(f"{thehive_url.rstrip('/')}{path}", data=data, method=method, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=20) as resp:
            raw = resp.read().decode("utf-8")
            return json.loads(raw) if raw.strip() else None
    except urllib.error.HTTPError as exc:
        raise RuntimeError(f"TheHive {method} {path} -> HTTP {exc.code}: {exc.read().decode('utf-8', errors='replace')}")


def case_exists_in_thehive(thehive_url: str, api_key: str, alert_id: str) -> bool:
    """Server-side deduplication check using the alert-<id> tag."""
    target_tag = f"alert-{alert_id}"
    res = hive_request(
        thehive_url,
        api_key,
        "/api/v1/query",
        method="POST",
        body={"query": [{"_name": "listCase"}]},
    )
    return any(target_tag in (c.get("tags") or []) for c in (res or []))


def to_observables(alert: dict, alert_id: str) -> list[dict]:
    rule = alert.get("rule", {})
    data = alert.get("data", {})
    agent = alert.get("agent", {})

    obs = [
        {"dataType": "other", "data": str(rule.get("id", "unknown")), "message": "Originating Wazuh rule ID", "tags": ["wazuh-rule"]},
        {"dataType": "other", "data": str(alert_id), "message": "Unique Wazuh alert ID", "tags": ["wazuh-alert-id"]},
        {"dataType": "other", "data": str(agent.get("name", "unknown")), "message": "Affected host / Wazuh agent", "tags": ["host"]},
    ]
    if data.get("srcip"):
        obs.append({"dataType": "ip", "data": str(data["srcip"]), "message": "Source IP extracted from alert", "tags": ["attacker-ip"], "ioc": True})
    if data.get("dstuser"):
        obs.append({"dataType": "other", "data": str(data["dstuser"]), "message": "Targeted username", "tags": ["username"]})
    fim_path = (alert.get("syscheck") or {}).get("path") or data.get("file")
    if fim_path:
        obs.append({"dataType": "filename", "data": str(fim_path), "message": "Modified file path (FIM)", "tags": ["fim"]})
    return obs


def create_case_from_alert(thehive_url: str, api_key: str, hit: dict) -> tuple[int, int]:
    alert = hit["_source"]
    alert_id = str(alert.get("id") or hit["_id"])
    rule = alert.get("rule", {})
    agent = alert.get("agent", {})
    rule_id = str(rule.get("id", "unknown"))
    rule_level = int(rule.get("level", 0))
    severity = map_level_to_severity(rule_level)
    groups = [str(g) for g in rule.get("groups", [])[:4]]

    tags = list(dict.fromkeys(["wazuh", "automated", f"rule-{rule_id}", f"alert-{alert_id}"] + groups))
    case_body = {
        "title": f"[AUTO][WAZUH] {rule.get('description', 'Security Alert')} (Rule {rule_id})",
        "description": (
            f"**Automated Alert-to-Case Promotion (Phase 9)**\n\n"
            f"- **Wazuh Alert ID**: `{alert_id}`\n"
            f"- **Rule**: `{rule_id}` (Level `{rule_level}` -> TheHive Severity `{severity}`)\n"
            f"- **Agent / Host**: `{agent.get('name', 'unknown')}` (`{agent.get('ip', 'n/a')}`)\n"
            f"- **Timestamp**: `{alert.get('timestamp', 'n/a')}`\n\n"
            f"```json\n{json.dumps(alert, indent=2)}\n```"
        ),
        "severity": severity,
        "tlp": 2,
        "pap": 2,
        "tags": tags,
        "template": CASE_TEMPLATE,
    }
    case = hive_request(thehive_url, api_key, "/api/case", method="POST", body=case_body)
    case_id = case["_id"]
    case_num = case.get("caseId")

    observables = to_observables(alert, alert_id)
    for obs in observables:
        hive_request(thehive_url, api_key, f"/api/case/{case_id}/artifact", method="POST", body=obs)

    return case_num, len(observables)


def run_cycle(indexer_url: str, indexer_pass: str, thehive_url: str, api_key: str, state_file: str, seed_only: bool = False) -> tuple[int, int]:
    seen_ids = load_state(state_file)
    hits = poll_wazuh_alerts(indexer_url, indexer_pass)
    created = 0
    skipped = 0

    for hit in reversed(hits):
        alert = hit["_source"]
        alert_id = str(alert.get("id") or hit["_id"])
        if alert_id in seen_ids:
            skipped += 1
            continue

        if seed_only:
            seen_ids.add(alert_id)
            skipped += 1
            continue

        if case_exists_in_thehive(thehive_url, api_key, alert_id):
            seen_ids.add(alert_id)
            skipped += 1
            continue

        case_num, obs_count = create_case_from_alert(thehive_url, api_key, hit)
        seen_ids.add(alert_id)
        created += 1
        rule = alert.get("rule", {})
        print(f"[CREATED] Case #{case_num} <- Alert {alert_id} (rule={rule.get('id')}, lvl={rule.get('level')}, observables={obs_count})")

    save_state(state_file, seen_ids)
    return created, skipped


def main() -> None:
    parser = argparse.ArgumentParser(description="Wazuh/OpenSearch -> TheHive 4 Alert-to-Case Connector")
    parser.add_argument("--once", action="store_true", help="Run a single polling cycle and exit")
    parser.add_argument("--daemon", action="store_true", help="Run continuously on a polling interval")
    parser.add_argument("--interval", type=int, default=15, help="Polling interval in seconds (default: 15)")
    parser.add_argument("--seed-existing", action="store_true", help="Mark current alerts as seen without creating cases")
    parser.add_argument("--state-file", default=DEFAULT_STATE_FILE, help="Path to deduplication state JSON")
    args = parser.parse_args()

    wz_env = load_env_file(DEFAULT_WAZUH_ENV)
    th_env = load_env_file(DEFAULT_THEHIVE_ENV)
    indexer_pass = os.environ.get("WAZUH_INDEXER_PASSWORD") or wz_env.get("WAZUH_INDEXER_PASSWORD")
    api_key = os.environ.get("THEHIVE_API_KEY") or th_env.get("THEHIVE_API_KEY")

    if not indexer_pass:
        raise RuntimeError("WAZUH_INDEXER_PASSWORD not set and not found in monitoring/wazuh/.env")
    if not api_key:
        raise RuntimeError("THEHIVE_API_KEY not set and not found in ir/thehive/.env")

    if args.seed_existing:
        created, skipped = run_cycle(DEFAULT_INDEXER_URL, indexer_pass, DEFAULT_THEHIVE_URL, api_key, args.state_file, seed_only=True)
        print(f"[SEED] Marked {skipped} existing alert(s) as processed in '{args.state_file}'.")
        return

    if args.daemon and not args.once:
        print(f"[DAEMON] Polling {DEFAULT_INDEXER_URL} every {args.interval}s (threshold >= {RULE_LEVEL_THRESHOLD}, critical rules={CRITICAL_RULE_IDS})...")
        while True:
            try:
                created, skipped = run_cycle(DEFAULT_INDEXER_URL, indexer_pass, DEFAULT_THEHIVE_URL, api_key, args.state_file)
                print(f"[CYCLE] created={created}, skipped_dedup={skipped}")
            except Exception as exc:
                print(f"[ERROR] Polling cycle failed: {exc}", file=sys.stderr)
            time.sleep(args.interval)
    else:
        created, skipped = run_cycle(DEFAULT_INDEXER_URL, indexer_pass, DEFAULT_THEHIVE_URL, api_key, args.state_file)
        print(f"[SUMMARY] created={created}, skipped_dedup={skipped}")


if __name__ == "__main__":
    main()
