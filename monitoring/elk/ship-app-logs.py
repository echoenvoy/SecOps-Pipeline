"""
Lightweight Application Log Shipper -> Elasticsearch/OpenSearch Indexer (app-logs-*)
Ref: Implementation Plan (Phase 7) & Issue #11
Fetches live logs from target-app pods on kind-devsecops-lab and bulk-indexes
structured documents into app-logs-YYYY.MM.DD with deterministic IDs (idempotent).
Uses Python standard library only (zero extra RAM overhead on laptop-scale lab).
"""
import base64
import hashlib
import json
import os
import re
import ssl
import subprocess
import urllib.request
from datetime import datetime, timezone

INDEXER_URL = os.environ.get("INDEXER_URL", "https://127.0.0.1:9200")
NAMESPACE = os.environ.get("K8S_NAMESPACE", "devsecops-app")
ENV_FILE = os.environ.get("WAZUH_ENV_FILE", "monitoring/wazuh/.env")

LOG_LINE_RE = re.compile(
    r"^(?P<ts>\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2},\d{3}) \[(?P<level>[A-Z]+)\] (?P<msg>.*)$"
)
EVENT_RE = re.compile(r"\[(?P<event>AUTH_FAILURE|AUTH_SUCCESS|NOTE_ACCESS)\]")
KV_RE = re.compile(r"\b(user|ip|note_id|is_private|owner_id)=([^\s]+)")


def load_indexer_password() -> str:
    if os.environ.get("WAZUH_INDEXER_PASSWORD"):
        return os.environ["WAZUH_INDEXER_PASSWORD"]
    with open(ENV_FILE, "r", encoding="utf-8") as fh:
        for line in fh:
            if line.startswith("WAZUH_INDEXER_PASSWORD="):
                return line.split("=", 1)[1].strip()
    raise RuntimeError(f"WAZUH_INDEXER_PASSWORD not found in {ENV_FILE}")


def parse_line(pod_name: str, raw_line: str) -> dict:
    raw_line = raw_line.strip()
    now_iso = datetime.now(timezone.utc).isoformat()
    doc = {
        "@timestamp": now_iso,
        "service": "target-app",
        "kubernetes": {"namespace": NAMESPACE, "pod": pod_name},
        "level": "INFO",
        "event_type": "HTTP_ACCESS",
        "message": raw_line,
    }

    m = LOG_LINE_RE.match(raw_line)
    if m:
        ts_str = m.group("ts").replace(",", ".")
        try:
            dt = datetime.strptime(ts_str, "%Y-%m-%d %H:%M:%S.%f").replace(tzinfo=timezone.utc)
            doc["@timestamp"] = dt.isoformat()
        except ValueError:
            pass
        doc["level"] = m.group("level")
        msg = m.group("msg")
        doc["message"] = msg
        em = EVENT_RE.search(msg)
        if em:
            doc["event_type"] = em.group("event")
        for k, v in KV_RE.findall(msg):
            doc[k] = v
    elif "GET /health" in raw_line:
        doc["event_type"] = "HEALTHCHECK"
    elif "POST /api/login" in raw_line:
        doc["event_type"] = "HTTP_LOGIN"
    elif "GET /api/notes" in raw_line:
        doc["event_type"] = "HTTP_NOTE"

    return doc


def fetch_pod_logs() -> list[tuple[str, str]]:
    pods_out = subprocess.check_output(
        ["kubectl", "-n", NAMESPACE, "get", "pods", "-l", "app=target-app", "-o", "jsonpath={.items[*].metadata.name}"],
        text=True,
    ).strip()
    if not pods_out:
        return []
    entries = []
    for pod in pods_out.split():
        logs = subprocess.check_output(
            ["kubectl", "-n", NAMESPACE, "logs", pod, "--tail=200"],
            text=True,
            errors="replace",
        )
        for line in logs.splitlines():
            if line.strip():
                entries.append((pod, line))
    return entries


def main() -> None:
    entries = fetch_pod_logs()
    if not entries:
        print("No pod logs found.")
        return

    index_name = f"app-logs-{datetime.now(timezone.utc).strftime('%Y.%m.%d')}"
    lines = []
    for pod, raw in entries:
        doc = parse_line(pod, raw)
        doc_id = hashlib.sha256(f"{pod}|{raw}".encode("utf-8")).hexdigest()[:24]
        lines.append(json.dumps({"index": {"_index": index_name, "_id": doc_id}}))
        lines.append(json.dumps(doc))
    payload = ("\n".join(lines) + "\n").encode("utf-8")

    pw = load_indexer_password()
    auth = base64.b64encode(f"admin:{pw}".encode("utf-8")).decode("utf-8")
    ctx = ssl._create_unverified_context()

    # Ensure single-node friendly index settings (number_of_replicas=0 -> green health)
    tpl_body = json.dumps({
        "index_patterns": ["app-logs-*"],
        "template": {"settings": {"number_of_shards": 1, "number_of_replicas": 0}},
    }).encode("utf-8")
    urllib.request.urlopen(urllib.request.Request(
        f"{INDEXER_URL}/_index_template/secops-app-logs",
        data=tpl_body,
        method="PUT",
        headers={"Authorization": f"Basic {auth}", "Content-Type": "application/json"},
    ), context=ctx, timeout=10).read()
    # Apply replicas=0 on today's index if it already exists
    try:
        urllib.request.urlopen(urllib.request.Request(
            f"{INDEXER_URL}/{index_name}/_settings",
            data=json.dumps({"index": {"number_of_replicas": 0}}).encode("utf-8"),
            method="PUT",
            headers={"Authorization": f"Basic {auth}", "Content-Type": "application/json"},
        ), context=ctx, timeout=10).read()
    except Exception:
        pass

    req = urllib.request.Request(
        f"{INDEXER_URL}/_bulk?refresh=true",
        data=payload,
        method="POST",
        headers={
            "Authorization": f"Basic {auth}",
            "Content-Type": "application/x-ndjson",
        },
    )
    resp = json.loads(urllib.request.urlopen(req, context=ctx, timeout=15).read().decode("utf-8"))
    errors = sum(1 for item in resp.get("items", []) if item.get("index", {}).get("error"))
    print(f"Indexed {len(entries)} app log line(s) into '{index_name}' (errors={errors}).")


if __name__ == "__main__":
    main()
