# SecOps-Pipeline — Complete Manual & Automated Testing Guide

This guide covers how to test **every feature** of **SecOps-Pipeline** (Phases 0–10), both **automatically** (using the repository's verification scripts) and **manually** (CLI + Web UI), along with the **exact expected results and visual UI elements** to verify on each page.

---

## 0. Prerequisites & Local Service Endpoints

Ensure Docker Desktop (WSL2), `kind`, `kubectl`, `python`, and `semgrep` are installed and running.

| Service / UI | URL | Credentials / Location (Gitignored) |
| :--- | :--- | :--- |
| **Target Flask App** (via `kubectl port-forward`) | `http://127.0.0.1:8080` | `admin`/`admin123`, `alice`/`alice123`, `bob`/`bob123` |
| **Local Docker Registry** | `http://127.0.0.1:5000/v2/_catalog` | None (bound to `127.0.0.1`) |
| **SonarQube Community Edition** | `http://127.0.0.1:9000` | `sonar-admin.env` / `sonar-project.token` |
| **Wazuh / OpenSearch SOC Dashboards** | `https://127.0.0.1:8443` | `monitoring/wazuh/.env` (`admin`) |
| **Wazuh Indexer API** | `https://127.0.0.1:9200` | `monitoring/wazuh/.env` (`admin`) |
| **TheHive 4 (Incident Response)** | `http://127.0.0.1:9001` | `ir/thehive/.env` (`analyst@secops.local` + API key) |

> **Tip (Low-RAM hosts):** Keep SonarQube stopped (`docker stop sonarqube`) when running Wazuh + TheHive + `kind` simultaneously unless testing Phase 4.

---

## 1. One-Command Automated End-to-End Test (Phase 10 Orchestrator)

Runs the full **Shift-Left → Shift-Right** lifecycle (`Phase 3`, `Phase 5`, `Phase 6`, `Phase 7`, `Phase 8–9`) in one command:

```powershell
# Default (Wazuh + ELK + TheHive + kind + Semgrep)
powershell -ExecutionPolicy Bypass -File ci/demo-e2e.ps1

# Include Phase 4 SonarQube Quality Gate (requires sonarqube container running)
powershell -ExecutionPolicy Bypass -File ci/demo-e2e.ps1 -IncludeSonarQube

# Optional partial runs
powershell -ExecutionPolicy Bypass -File ci/demo-e2e.ps1 -SkipShiftRight
powershell -ExecutionPolicy Bypass -File ci/demo-e2e.ps1 -SkipShiftLeft
```

### Expected Result
- Every stage exits with code `0` and prints `PASS` in the summary table:
  - `Phase 3` — Semgrep SAST Gate (Before / After): `PASS`
  - `Phase 4` — SonarQube Quality Gate (if `-IncludeSonarQube`): `PASS`
  - `Phase 5` — Hardened Docker Build & Push + K8s Rollout: `PASS`
  - `Phase 6` — Wazuh Runtime Attack Detection (Brute-Force, IDOR, FIM): `PASS`
  - `Phase 7` — ELK / OpenSearch SOC Dashboards & Latency Probe: `PASS`
  - `Phase 8-9` — TheHive Alert-to-Case Automation & Deduplication: `PASS`
- Final line: `[SUCCESS] Complete Shift-Left -> Shift-Right lifecycle verified!`
- Metrics JSON written to `reports/e2e-metrics.json` (gitignored).

---

## 2. Feature 1 — Target Flask Application & Intentional Vulnerabilities (Phase 1)

### A. Automated Test
If testing the standalone container (`target-app`) or inside a Kubernetes pod:
```powershell
docker cp tests/test_endpoints.py target-app:/app/test_endpoints.py
docker exec target-app python /app/test_endpoints.py
```
**Expected Output:**
```text
Running Phase 1 Verification Test Suite...
[PASS] Healthcheck
[PASS] SQLi Auth Bypass
[PASS] SQLi Search Extracted 3 records
[PASS] Reflected XSS
[PASS] IDOR
[PASS] Weak Crypto (MD5)
[PASS] Auth Failure Telemetry (401 emitted)

ALL PHASE 1 TESTS PASSED SUCCESSFULLY!
```

### B. Manual & Visual UI Test (`http://127.0.0.1:8080`)
Expose the Kubernetes service locally in a terminal:
```powershell
kubectl -n devsecops-app port-forward svc/target-app 8080:80
```

| Page / Action | How to Test | Expected Visual / Functional Result |
| :--- | :--- | :--- |
| **Health Endpoint** (`GET /health`) | Open `http://127.0.0.1:8080/health` | JSON response `{"status": "UP"}` with HTTP `200`. |
| **Home Page** (`GET /`) | Open `http://127.0.0.1:8080/` | Dark-themed page titled **"Welcome to DevSecOps Target Application"** with 3 cards:<br>1. `1. Greeting Generator (Reflected XSS Test)`<br>2. `2. Database Search (SQL Injection Test)`<br>3. `3. Confidential Notes Viewer (IDOR Test)` (shows yellow warning *"Please Login to access the notes service"* when logged out). |
| **Reflected XSS** (`/?name=...`) | Enter `<script>alert('XSS')</script>` in Card 1 and click **Greet Me** | Browser executes the alert popup (or renders raw HTML in the **Output:** box) because Jinja2 uses `{{ greeting_html \| safe }}`. |
| **SQL Injection** (`/?search=...`) | Enter `' OR '1'='1` in Card 2 and click **Search Database** | Results table appears listing **all 3 users** (`admin`, `alice`, `bob`) with columns `ID`, `Username`, `Role`, `Email`. |
| **Login Page** (`GET /login`) | Open `http://127.0.0.1:8080/login` | **Sign In** card with Username/Password fields and **Test Credentials** list (`admin`/`admin123`, `alice`/`alice123`, `bob`/`bob123`). |
| **Failed Login Telemetry** | Submit `admin` with a wrong password | Red alert banner appears on `/login`; pod logs emit `AUTH_FAILURE` (`HTTP 401`) for Wazuh detection. |
| **IDOR** (`/?note_id=2`) | Log in as `alice` (`alice123`, User ID `2`), then enter `2` in Card 3 and click **Fetch Note** | Displays note card with blue left border showing **(Owner User ID: 3)** (belongs to `bob`, not `alice`) and private content `"Q3 Salary details and internal accounting credentials."`. |

---

## 3. Feature 2 — CI/CD Pipeline Skeleton & GitHub Actions (Phase 2)

### A. Automated Test
```powershell
powershell -ExecutionPolicy Bypass -File ci/simulate-pipeline.ps1
```
**Expected Output:**
- Stage 1 (SAST), Stage 2 (Quality Gate), Stage 3 (Docker Build), and Stage 4 (K8s Deploy) execute sequentially.
- Final status: `PIPELINE RUN STATUS: GREEN (ALL 4 STAGES COMPLETED IN ORDER)`.

### B. Visual UI Test (GitHub Actions)
Open your repository's **Actions** tab on GitHub and click the latest **DevSecOps CI/CD Security & Monitoring Pipeline** run:
- **Expected Visual Result:** Workflow graph displaying Stage 1 (`SAST (Semgrep)`), Stage 2 (`Quality Gate`), Stage 3 (`Build`), and Stage 4 (`Deploy`). On branches with vulnerable `app/`, Stage 1 shows a red `X` and downstream stages are skipped.

---

## 4. Feature 3 — SAST Security Gate with Semgrep (Phase 3)

### A. Automated Test (Before / After)
```powershell
powershell -ExecutionPolicy Bypass -File ci/verify-sast-gates.ps1
```
**Expected Output:**
```text
Scenario 1 (Vulnerable Code) : Exit Code 1 -> GATE ENFORCED (BLOCKED) [PASS]
Scenario 2 (Remediated Code) : Exit Code 0 -> PIPELINE PASSED (GREEN)   [PASS]
[SUCCESS] Phase 3 SAST integration and Shift-Left gating successfully verified!
```
- **Scenario 1 (`app/`):** Detects **16 findings** (`15 ERROR`, `1 WARN`) across SQLi, MD5, XSS, IDOR, and hardcoded secrets; halts pipeline with exit code `1`.
- **Scenario 2 (`app_remediated/`):** Detects **0 findings**; exits with code `0`.
- Generates `reports/semgrep.json` and `reports/semgrep.sarif`.

### B. Manual Single-Target Scan
```powershell
powershell -ExecutionPolicy Bypass -File ci/run-sast.ps1 -TargetDir app
powershell -ExecutionPolicy Bypass -File ci/run-sast.ps1 -TargetDir app_remediated
```

---

## 5. Feature 4 — Code Quality & Security Gate with SonarQube (Phase 4)

### A. Automated Test (Before / After)
```powershell
docker compose -f security/sonar/docker-compose.yml up -d
powershell -ExecutionPolicy Bypass -File security/sonar/setup-sonarqube.ps1
powershell -ExecutionPolicy Bypass -File ci/verify-quality-gates.ps1
```
**Expected Output:**
```text
Scenario 1 (Vulnerable Code) : Exit Code 1 -> QUALITY GATE BLOCKED [PASS]
Scenario 2 (Remediated Code) : Exit Code 0 -> PIPELINE PASSED (GREEN) [PASS]
[SUCCESS] Phase 4 SonarQube Quality Gate before/after verified!
```

### B. Visual UI Test (`http://127.0.0.1:9000`)
Log in using the credentials in `sonar-admin.env`:
- **Projects Overview:** Shows the scanned project with a **Red `Failed`** Quality Gate badge after Scenario 1 (`app/`), and a **Green `Passed`** Quality Gate badge after Scenario 2 (`app_remediated/`).
- **Issues & Security Hotspots Tabs:** Lists detected Bugs, Vulnerabilities, Code Smells, and Security Hotspots (SQLi, MD5, XSS, hardcoded secrets).
- **Quality Gates → `SecOps-Strict`:** Displays the active custom gate enforcing zero tolerance on new security/reliability regressions.

---

## 6. Feature 5 — Hardened Container Build & Kubernetes Deployment (Phase 5)

### A. Automated Test
```powershell
powershell -ExecutionPolicy Bypass -File k8s/setup-local-registry.ps1
powershell -ExecutionPolicy Bypass -File ci/simulate-pipeline.ps1 -RealBuild -RealDeploy
```
**Expected Output:**
- Image built from `docker/Dockerfile`, verified non-root (`appuser`), tagged with Git SHA + `latest`, and pushed to `127.0.0.1:5000`.
- `kubectl rollout status` completes for `deployment/target-app` in namespace `devsecops-app`.
- Non-terminating pod security check returns `uid=1000(appuser) gid=1000(appuser)`.

### B. Manual Verification
```powershell
# 1. Check local registry catalog
curl.exe -s http://127.0.0.1:5000/v2/_catalog
# Expected: {"repositories":["target-app"]}

# 2. Check Kubernetes resources
kubectl -n devsecops-app get deploy,svc,pods -o wide
# Expected: deployment.apps/target-app 2/2 READY, service/target-app ClusterIP (80/TCP), 2 Running pods

# 3. Verify non-root user inside pod
kubectl -n devsecops-app exec deploy/target-app -- id
# Expected: uid=1000(appuser) gid=1000(appuser) groups=1000(appuser)
```

---

## 7. Feature 6 — Wazuh Runtime Monitoring, Brute-Force, IDOR & FIM (Phase 6)

### A. Automated Test
```powershell
powershell -ExecutionPolicy Bypass -File monitoring/wazuh/simulate-attacks.ps1
```
**Expected Output:**
```text
Brute-Force Rule 100102 (Level 12) : PASS (N alert(s))
IDOR Probe  Rule 100111 (Level 10) : PASS (N alert(s))
FIM Config  Rule 100120 (Level 12) : PASS (N alert(s))
```

### B. Manual Agent Check
```powershell
docker exec wazuh.manager /var/ossec/bin/agent_control -l
```
**Expected Output:** Lists `ID: 001, Name: kind-devsecops-node, IP: any, Active`.

### C. Visual UI Test (`https://127.0.0.1:8443`)
Log in with `admin` and the password from `monitoring/wazuh/.env` (`WAZUH_INDEXER_PASSWORD`):
- **Agents Management:** `kind-devsecops-node` (`ID: 001`) shows a green **`Active`** status badge.
- **Threat Hunting / Security Events:** Displays triggered alerts for:
  - **Rule `100102` (Level 12):** Brute-force attack detected (5+ failed logins in 60s from `203.0.113.42`).
  - **Rule `100111` (Level 10):** Suspicious IDOR-like note enumeration (5+ accesses in 60s).
  - **Rule `100120` (Level 12):** Critical FIM violation on `/etc/secops-app/config.py`.
- **File Integrity Monitoring (FIM):** Shows the `/etc/secops-app/config.py` modification event with timestamp, agent `kind-devsecops-node`, and SHA256 checksum diff.

---

## 8. Feature 7 — Centralized Log Analytics & SOC Dashboards (Phase 7)

### A. Automated Test
```powershell
powershell -ExecutionPolicy Bypass -File monitoring/elk/build-dashboards.ps1
powershell -ExecutionPolicy Bypass -File monitoring/elk/verify-elk-dashboards.ps1
```
**Expected Output:**
- Confirms `wazuh-alerts-*` and `app-logs-*` indices are populated.
- Confirms all saved objects are imported/exported (`monitoring/elk/secops-soc-dashboards.ndjson`).
- Measures live event-to-indexed ingestion latency (typically ~`5–8s`) and passes all panel aggregation checks.

### B. Visual UI Test (`https://127.0.0.1:8443`)
- **SOC Overview Dashboard** (`https://127.0.0.1:8443/app/dashboards#/view/secops-soc-overview-dashboard`):
  Displays **`SecOps-Pipeline — SOC Overview Dashboard`** containing **5 visualizations**:
  1. `SecOps — Total Security Alerts` (metric counter)
  2. `SecOps — Alert Volume Over Time by Rule Level` (time-series chart)
  3. `SecOps — Top 10 Rule IDs & Descriptions` (data table / bar chart)
  4. `SecOps — Auth Failures by Source IP & Agent` (breakdown chart)
  5. `SecOps — MITRE ATT&CK Tactics Distribution` (tactic chart)
- **Discover** (`https://127.0.0.1:8443/app/discover`):
  - Switching index pattern between `wazuh-alerts-*` and `app-logs-*` shows live structured JSON logs (`AUTH_FAILURE`, `NOTE_ACCESS`, `syscheck` FIM events).
  - Opening **Saved Searches** shows `SecOps — High-Severity Alerts (level >= 10)` and `SecOps — Authentication Failures`.

---

## 9. Feature 8 — Incident Response Case Management with TheHive 4 (Phase 8)

### A. Automated Test
```powershell
powershell -ExecutionPolicy Bypass -File ir/thehive/walkthrough-test-case.ps1
```
**Expected Output:**
- Picks a live Wazuh Level 12 alert, creates a TheHive case using template `wazuh-alert`, attaches 4 observables, completes all 4 tasks (`Triage`, `Containment`, `Eradication`, `Lessons Learned`), and resolves the case (`Resolved` / `TruePositive`).

### B. Visual UI Test (`http://127.0.0.1:9001`)
Log in using `analyst@secops.local` and the password in `ir/thehive/.env`:
- **Cases List:** Displays `[WAZUH]` incident cases with severity badge (`High`), tags (`wazuh`, `secops-pipeline`, `soc`), and status (`Resolved` for the walkthrough case).
- **Case → Tasks Tab:** Shows the 4 playbook tasks (`Triage`, `Containment`, `Eradication`, `Lessons Learned`) marked **`Completed`**.
- **Case → Observables Tab:** Shows extracted IOCs/observables (`ip`: `203.0.113.42`, `username`: `admin`, `host`: `kind-devsecops-node`, `filename`: `/etc/secops-app/config.py`, `wazuh-rule`, `wazuh-alert-id`).

---

## 10. Feature 9 — Automated Alert-to-Case Connector & Deduplication (Phase 9)

### A. Automated Test
```powershell
powershell -ExecutionPolicy Bypass -File ir/thehive/connector/verify-automation.ps1
```
**Expected Output:**
- `[1/4]` Seeds `ir/thehive/connector/state.json` with existing alerts.
- `[2/4]` Triggers live Phase 6 simulated attack (Brute-Force + IDOR + FIM).
- `[3/4]` First connector poll (`alert_to_case.py --once`) prints `[CREATED] Case #...` and `[SUMMARY] created=<N>, skipped_dedup=...` (`N >= 1`).
- `[4/4]` Second connector poll prints `[SUMMARY] created=0, skipped_dedup=...` and `PHASE 9 ALERT-TO-CASE AUTOMATION VERIFICATION: PASS`.

### B. Continuous Daemon Mode (Manual)
```powershell
powershell -ExecutionPolicy Bypass -File ir/thehive/connector/run-connector.ps1 -Daemon -IntervalSeconds 15
```
Trigger any attack (e.g., 6 wrong logins on `http://127.0.0.1:8080/login`) and watch the connector automatically create a case within 15–30 seconds.

### C. Visual UI Test (`http://127.0.0.1:9001`)
Refresh the **Cases** list in TheHive 4:
- New cases appear automatically with title prefix **`[AUTO][WAZUH]`**, status **`New`** (Open), severity **`High`** (for Level 12) or **`Medium`** (for Level 10), tag **`alert-<wazuh_alert_id>`**, pre-populated **Observables**, and the 4 response **Tasks** ready for analyst triage.
