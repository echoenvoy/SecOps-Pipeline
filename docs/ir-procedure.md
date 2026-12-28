# Manual SOC Incident Response Procedure (`docs/ir-procedure.md`)

**Project**: SecOps-Pipeline (EHTP)  
**Scope**: Alert qualification, triage, investigation, and case closure workflow between **Wazuh / OpenSearch Dashboards (ELK)** and **TheHive 4**.  
**Ref**: Specification Document Section 5.4 & Implementation Plan Phase 8.

---

## 1. Roles & Responsibilities

| Role | Responsibility | Primary Tool |
| :--- | :--- | :--- |
| **SOC Analyst (Tier 1)** | Monitors SOC Overview Dashboard, verifies alerts, extracts observables, opens cases | OpenSearch Dashboards (`https://127.0.0.1:8443`), TheHive (`http://127.0.0.1:9001`) |
| **Incident Responder (Tier 2)** | Executes Containment, Eradication, and Lessons Learned tasks; closes cases | TheHive, `kubectl`, Wazuh Manager |
| **Platform / DevSecOps Engineer** | Feeds lessons learned back into Semgrep rules, SonarQube gates, and `k8s/` hardening | GitHub CI/CD, `security/`, `monitoring/wazuh/` |

---

## 2. Severity Mapping (Wazuh Rule Level → TheHive)

In alignment with **Specification Document Section 5.4**:

| Wazuh Rule Level | Qualification Action | TheHive Severity | Example Rules |
| :---: | :--- | :---: | :--- |
| **`< 7`** | **Logged only** — retained for audit & baseline correlation | — *(no case)* | `100100` (Lvl 3 login success), `100101` (Lvl 5 single failure), `100110` (Lvl 4 note access) |
| **`7 – 11`** | **Manual SOC review** in Discover / SOC Overview Dashboard; open case if confirmed actionable | **Medium (`2`)** | `100103` (Lvl 10 SQLi login error), `100111` (Lvl 10 IDOR enumeration) |
| **`>= 12`** | **High-priority incident** — open immediately (automated in Phase 9) | **High (`3`)** | `100102` (Lvl 12 brute-force attack), `100120` (Lvl 12 FIM `config.py` modification) |

> **Note:** Default TLP is **`2` (AMBER)** and PAP is **`2` (AMBER)** for internal security incidents.

---

## 3. Manual Alert-to-Case Workflow

### Step 1 — Monitor & Qualify (OpenSearch Dashboards)
1. Open the **SOC Overview Dashboard**: `https://127.0.0.1:8443/app/dashboards#/view/secops-soc-overview-dashboard`.
2. Review **High-Severity Alerts (`rule.level >= 10`)** and **Auth Failures by Source IP & Agent**.
3. Confirm the event is not a planned maintenance/test activity (check alert timestamp, `agent.name`, `data.srcip`, and `full_log`).

### Step 2 — Create Case from Template (`wazuh-alert`)
1. Log in to **TheHive** (`http://127.0.0.1:9001`) using the SOC analyst account (credentials in gitignored `ir/thehive/.env`).
2. Click **+ New Case** → select template **`wazuh-alert`**.
3. Set:
   - **Title**: `[WAZUH] <rule.description> (Rule <rule.id>)`
   - **Severity**: Mapped using Section 2 above.
   - **Tags**: `wazuh`, rule group(s) (e.g., `brute_force`, `fim`, `idor`), `rule-<id>`.
   - **Description**: Alert timestamp, Wazuh alert ID, agent name, rule ID/level, MITRE ATT&CK tactic/technique, and sanitized raw JSON payload.

### Step 3 — Attach Observables (Traceability Requirement)
Every case **must** attach originating alert observables:
- **`ip`**: Attacker / source IP (`data.srcip`, e.g., `203.0.113.42`).
- **`other`** (tagged `username`): Targeted account (`data.dstuser`, e.g., `admin`).
- **`other`** (tagged `host`): Affected agent/host (`agent.name`, e.g., `kind-devsecops-node`).
- **`other`** (tagged `wazuh-rule`): Originating rule ID (e.g., `100102`).
- **`other`** (tagged `wazuh-alert-id`): Unique Wazuh alert ID for deduplication.
- **`file`** *(if FIM)*: Modified file path (e.g., `/etc/secops-app/config.py`).

### Step 4 — Execute Investigation Tasks
Work sequentially through the 4 template tasks (moving each `Waiting` → `InProgress` → `Completed` with task logs documenting evidence and actions):
1. **Triage**: Verify alert, confirm scope and affected pods/users, extract observables.
2. **Containment**: Block source IP / rotate credentials / isolate affected workload.
3. **Eradication**: Remediate vulnerability, restore tampered files, redeploy hardened image.
4. **Lessons Learned**: Record detection latency, false-positive tuning, and Shift-Left follow-ups.

### Step 5 — Close Case
1. Close the case with the appropriate **Resolution Status**:
   - `TruePositive` — Confirmed attack or unauthorized change.
   - `FalsePositive` — Benign/expected activity (tune Wazuh rule accordingly).
   - `Indeterminate` — Insufficient evidence.
2. Record a concise **Summary** referencing the root cause, containment action, and follow-up PR/issue.

---

## 4. Reproducible Lab Walkthrough
To demonstrate a full `New` → `Closed` case lifecycle using a real Phase 6 alert from `wazuh-alerts-*`:
```powershell
powershell -ExecutionPolicy Bypass -File ir/thehive/walkthrough-test-case.ps1
```
