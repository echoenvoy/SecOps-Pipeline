# DevSecOps CI/CD Security & Monitoring Platform

**École Hassania des Travaux Publics (EHTP)** — Computer Engineering  
*Prepared by: Amhidi Hamza*  
*Academic Year: 2026–2027*

---

## 1. Project Overview

Modern software development demands rapid deployment through CI/CD pipelines without compromising application security. This project demonstrates a complete end-to-end DevSecOps lifecycle connecting:
1. **Shift-Left Security**: Static Application Security Testing (SAST) and automated Quality & Security Gates preventing vulnerable code from reaching production.
2. **Containerized Orchestration**: Automated container build (Docker) and cluster deployment (Kubernetes).
3. **Shift-Right Security Operations (SOC)**: Continuous runtime monitoring (Wazuh HIDS/SIEM), centralized log analytics and dashboarding (Elastic Stack / ELK), and structured Incident Response and Case Management (TheHive).

```mermaid
flowchart LR
    Dev["Developer<br/>(git push)"] --> S1["Stage 1: SAST<br/>Semgrep"]
    S1 -->|Pass| S2["Stage 2: Quality Gate<br/>SonarQube"]
    S2 -->|Pass| S3["Stage 3: Build<br/>Docker (non-root)"]
    S3 -->|Push| S4["Stage 4: Deploy<br/>Kubernetes (kind)"]
    S4 --> RT["Runtime Pod<br/>(devsecops-app)"]
    RT -->|Logs & FIM| WZ["Wazuh Manager<br/>& Agent"]
    WZ -->|Alerts| ELK["OpenSearch &<br/>SOC Dashboards"]
    ELK -->|Level >= 12<br/>Auto-Case| TH["TheHive 4<br/>Incident Response"]
```

```
[Developer] 
    │
    ▼ (git push)
[CI/CD Pipeline]
    ├── Stage 1: SAST (Semgrep) ─────────────► [Blocks Vulnerable Code]
    ├── Stage 2: Quality Gate (SonarQube) ───► [Enforces Code & Security Standards]
    ├── Stage 3: Container Build (Docker) ───► [Builds Minimal, Non-Root Image]
    └── Stage 4: Orchestration (Kubernetes) ─► [Deploys to Cluster]
                                                       │
                                                       ▼
                                            [Runtime Environment]
                                                       │
                                                       ▼ (File changes, Brute-force attacks)
                                            [Wazuh Agent & Manager]
                                                       │
                                                       ▼ (Alert forwarding)
                                            [Elasticsearch & Kibana]
                                                       │
                                                       ▼ (Qualified Alerts / Connector)
                                            [TheHive Incident Response]
```

---

## 2. Technology Stack

| Layer | Technology | Purpose |
|---|---|---|
| **Target Application** | Python (Flask) / Node.js | Microservice with intentional, documented vulnerabilities |
| **Containerization** | Docker | Minimal, pinned base images, non-root user execution |
| **Orchestration** | Kubernetes (Docker Desktop / kind) | Declarative deployment manifests, cluster isolation |
| **Version Control & CI** | Git & CI Runner | Pipeline automation on push/merge requests |
| **SAST** | Semgrep | Pattern-matched vulnerability scanning (OWASP Top 10) |
| **Quality & Security Gate** | SonarQube | Code smells, security hotspots, quality gate enforcement |
| **Runtime HIDS / SIEM** | Wazuh | Log analysis, File Integrity Monitoring (FIM), anomaly detection |
| **Log Analytics** | Elastic Stack (ELK) | Centralized log indexing, search, and Kibana dashboards |
| **Incident Response** | TheHive | Case management, observable enrichment, task tracking |

---

## 3. Repository Structure

```text
devsecops-platform/
├── app/                  # Target application source code (vulnerable baseline)
├── app_remediated/       # Remediated application source code (SAST clean reference)
├── docker/               # Dockerfiles and container configurations
├── k8s/                  # Kubernetes manifests & local registry bootstrap
│   ├── namespace.yaml    # Dedicated devsecops-app namespace
│   ├── configmap.yaml    # Non-sensitive runtime configuration
│   ├── secret.yaml.example # Secret template (real Secret generated at deploy)
│   ├── deployment.yaml   # Hardened 2-replica Deployment (UID 1000, probes)
│   ├── service.yaml      # Internal ClusterIP Service (port 80 -> 8080)
│   └── setup-local-registry.ps1 # Local registry:2 + kind containerd mirror
├── ci/                   # CI/CD pipeline definition files and runners
│   ├── run-sast.ps1      # Semgrep SAST execution & reporting runner
│   ├── run-quality-gate.ps1 # SonarQube Quality Gate scanner & reporting runner
│   ├── build-image.ps1   # Docker build, non-root check, SHA tag & push
│   ├── deploy-k8s.ps1    # Kubernetes rollout, Secret setup & /health probe
│   ├── simulate-pipeline.ps1 # Multi-stage pipeline execution simulator
│   ├── verify-sast-gates.ps1 # Phase 3 Before / After verification harness
│   ├── verify-quality-gates.ps1 # Phase 4 Before / After verification harness
│   └── demo-e2e.ps1      # Phase 10 unified Shift-Left + Shift-Right orchestrator
├── reports/              # SAST & Quality Gate reports (JSON / SARIF, gitignored)
├── security/
│   ├── semgrep/          # Custom Semgrep rules and scan policies
│   └── sonar/            # Docker Compose, Quality Gate policy & bootstrap script
├── monitoring/
│   ├── wazuh/            # Wazuh v4.9.0 Compose, rules, decoders, agent & attack scripts
│   └── elk/              # Log shipper, Filebeat config, SOC dashboards (NDJSON) & verifier
├── ir/
│   └── thehive/          # TheHive 4 Compose, wazuh-alert template, bootstrap & connector
├── docs/                 # Architectural diagrams, vulnerability inventory, IR runbook
└── Documentation/        # Official academic specification and detailed implementation plan
```

---

## 4. Implementation Roadmap (11 Phases)

- [x] **Phase 0 — Environment and Repository Setup**: Scaffolding, container networks, toolchain verification.
- [x] **Phase 1 — Target Application and Dockerization**: Web application with documented vulnerabilities and secure Dockerfile.
- [x] **Phase 2 — CI/CD Pipeline Skeleton**: Multi-stage automated pipeline runner.
- [x] **Phase 3 — SAST Integration with Semgrep**: Pipeline gate failing on high-severity vulnerabilities.
- [x] **Phase 4 — Code Quality Gate with SonarQube**: Complementary quality & security hotspot checks.
- [x] **Phase 5 — Containerized Build and Kubernetes Deployment**: Automated image build and Kubernetes deployment.
- [x] **Phase 6 — Wazuh Runtime Monitoring**: Wazuh agent/manager deployment, FIM, and brute-force detection.
- [x] **Phase 7 — Elastic Stack Integration**: Log centralization, indexing, and SOC Kibana dashboards.
- [x] **Phase 8 — Incident Response with TheHive**: Case management workflow from qualified alerts.
- [x] **Phase 9 — Alert-to-Case Automation (Optional)**: Connector script bridging alerts into TheHive cases.
- [ ] **Phase 10 — End-to-End Demonstration and Documentation**: Full before/after rehearsal, walkthrough, and demo recording.

> 📋 **Suivi d'avancement détaillé** : Consultez le fichier [AVANCEMENT.md](file:///c:/Users/Hamza/Downloads/projet%20s5/AVANCEMENT.md) pour le journal chronologique complet de chaque phase, les commandes exécutées et les résultats de validation.

---

## 5. Phase 0 Validation Checkpoint

To verify the setup:
1. Docker daemon active: `docker ps`
2. Dedicated network available: `docker network ls` (includes `devsecops-net`)
3. Kubernetes cluster available: `kubectl get nodes`
4. Repository committed: `git log`

## 6. Phase 1 Validation Checkpoint
Automated Python Suite (Runs all 7 checks in one command)
```powershell
docker cp tests/test_endpoints.py target-app:/app/test_endpoints.py
docker exec target-app python /app/test_endpoints.py
```
> **Expected Output:**
> ```text
> Running Phase 1 Verification Test Suite...
> [PASS] Healthcheck
> [PASS] SQLi Auth Bypass
> [PASS] SQLi Search Extracted 3 records
> [PASS] Reflected XSS
> [PASS] IDOR
> [PASS] Weak Crypto (MD5)
> [PASS] Auth Failure Telemetry (401 emitted)
> 
> ALL PHASE 1 TESTS PASSED SUCCESSFULLY!
> ```

## 7. Phase 2 Validation Checkpoint
Automated multi-stage pipeline simulation:
```powershell
powershell -ExecutionPolicy Bypass -File ci/simulate-pipeline.ps1
```
> **Expected Output:**
> ```text
> >>> STAGE 1: Static Application Security Testing (SAST) - [SUCCESS]
> >>> STAGE 2: Code Quality & Security Gate - [SUCCESS]
> >>> STAGE 3: Container Build & Packaging - [SUCCESS]
> >>> STAGE 4: Orchestration & Staging Deployment - [SUCCESS]
> PIPELINE RUN STATUS: GREEN (ALL 4 STAGES COMPLETED IN ORDER)
> ```

## 8. Phase 3 Validation Checkpoint
Automated Before / After SAST Quality Gate Demonstration Harness:
```powershell
powershell -ExecutionPolicy Bypass -File ci/verify-sast-gates.ps1
```
> **Expected Output:**
> ```text
> ================================================================================
> PHASE 3 SAST VERIFICATION SUMMARY
> ================================================================================
> Scenario 1 (Vulnerable Code) : Exit Code 1 -> GATE ENFORCED (BLOCKED) [PASS]
> Scenario 2 (Remediated Code) : Exit Code 0 -> PIPELINE PASSED (GREEN)   [PASS]
> ================================================================================
> [SUCCESS] Phase 3 SAST integration and Shift-Left gating successfully verified!
> ```

## 9. Phase 4 Validation Checkpoint
Start local SonarQube Community Edition, bootstrap the `SecOps-Strict` Quality Gate, and run the Before / After harness:
```powershell
docker compose -f security/sonar/docker-compose.yml up -d
powershell -ExecutionPolicy Bypass -File security/sonar/setup-sonarqube.ps1
powershell -ExecutionPolicy Bypass -File ci/verify-quality-gates.ps1
```
> **Expected Output:**
> ```text
> ================================================================================
> PHASE 4 QUALITY GATE VERIFICATION SUMMARY
> ================================================================================
> Scenario 1 (Vulnerable Code) : Exit Code 1 -> QUALITY GATE BLOCKED [PASS]
> Scenario 2 (Remediated Code) : Exit Code 0 -> PIPELINE PASSED (GREEN) [PASS]
> ================================================================================
> [SUCCESS] Phase 4 SonarQube Quality Gate before/after verified!
> ```
> Local dashboard: `http://127.0.0.1:9000` (credentials stored locally in gitignored `sonar-admin.env`, token in `sonar-project.token`).

## 10. Phase 5 Validation Checkpoint
Start the local registry (`localhost:5000`), build & push the non-root image, and deploy to `kind-devsecops-lab` (`devsecops-app` namespace):
```powershell
powershell -ExecutionPolicy Bypass -File k8s/setup-local-registry.ps1
powershell -ExecutionPolicy Bypass -File ci/simulate-pipeline.ps1 -RealBuild -RealDeploy
kubectl -n devsecops-app get deploy,svc,pods -o wide
```
> **Expected Output:**
> - `registry` running on `127.0.0.1:5000` connected to `devsecops-net` (`target-app` tagged with commit SHA and `latest`).
> - `deployment.apps/target-app` reports `2/2` ready pods running as `uid=1000(appuser)`.
> - `service/target-app` (`ClusterIP`, `80 -> 8080`) returns `{"status": "UP"}` on `/health` from inside the cluster.

## 11. Phase 6 Validation Checkpoint
Bootstrap secrets/TLS certs, start the Wazuh v4.9.0 stack on `devsecops-net`, enroll the agent on `kind-devsecops-lab`, and run the simulated attacks:
```powershell
powershell -ExecutionPolicy Bypass -File monitoring/wazuh/setup-wazuh.ps1
docker compose -f monitoring/wazuh/docker-compose.yml up -d
powershell -ExecutionPolicy Bypass -File monitoring/wazuh/install-agent-kind.ps1
powershell -ExecutionPolicy Bypass -File monitoring/wazuh/simulate-attacks.ps1
```
> **Expected Output:**
> - Agent `kind-devsecops-node` (`ID: 001`) reports **`Active`** on `wazuh.manager`.
> - `alerts.json` records **Rule `100102`** (Level 12 brute force), **Rule `100111`** (Level 10 IDOR enumeration), and **Rule `100120`** (Level 12 real-time FIM modification on `/etc/secops-app/config.py`).
> - Local dashboard: `https://127.0.0.1:8443` (credentials generated in gitignored `monitoring/wazuh/.env`).

## 12. Phase 7 Validation Checkpoint
Import & export the SOC dashboards (NDJSON), ship live `target-app` pod logs into `app-logs-*`, and verify aggregations and ingestion latency:
```powershell
powershell -ExecutionPolicy Bypass -File monitoring/elk/build-dashboards.ps1
powershell -ExecutionPolicy Bypass -File monitoring/elk/verify-elk-dashboards.ps1
```
> **Expected Output:**
> - Indices `wazuh-alerts-*` and `app-logs-*` populated and searchable in Discover.
> - Saved objects imported (`SecOps-Pipeline — SOC Overview Dashboard` + 5 visualizations + 2 saved searches + 2 index patterns) and exported to `monitoring/elk/secops-soc-dashboards.ndjson`.
> - Live event-to-indexed latency measured at ~`6.75s`!
> - SOC Dashboard URL: `https://127.0.0.1:8443/app/dashboards#/view/secops-soc-overview-dashboard`

## 13. Phase 8 Validation Checkpoint
Deploy TheHive 4 (`http://127.0.0.1:9001`), bootstrap org/analyst/template, and walk a real Phase 6 Wazuh alert from `New` to `Resolved`:
```powershell
powershell -ExecutionPolicy Bypass -File ir/thehive/setup-thehive.ps1 -InitConfigOnly
docker compose -f ir/thehive/docker-compose.yml up -d
powershell -ExecutionPolicy Bypass -File ir/thehive/setup-thehive.ps1
powershell -ExecutionPolicy Bypass -File ir/thehive/walkthrough-test-case.ps1
```
> **Expected Output:**
> - Organisation `SecOps-SOC`, analyst `analyst@secops.local`, and case template `wazuh-alert` (4 tasks) created.
> - Case created from a live Wazuh Level 12 alert with 4 observables, all 4 tasks completed (`Triage`, `Containment`, `Eradication`, `Lessons Learned`), and closed as `Resolved` / `TruePositive`.
> - Runbook: [docs/ir-procedure.md](docs/ir-procedure.md). Credentials & API key stored locally in gitignored `ir/thehive/.env`.

## 14. Phase 9 Validation Checkpoint
Run the automated Alert-to-Case connector (`ir/thehive/connector/alert_to_case.py`) end-to-end against live simulated attacks:
```powershell
powershell -ExecutionPolicy Bypass -File ir/thehive/connector/verify-automation.ps1
# Or run continuously in daemon mode:
powershell -ExecutionPolicy Bypass -File ir/thehive/connector/run-connector.ps1 -Daemon -IntervalSeconds 15
```
> **Expected Output:**
> - High-severity alerts (`rule.level >= 12` or critical rules `100102`, `100103`, `100111`, `100120`) automatically create enriched TheHive cases (`[AUTO][WAZUH] ...`) with observables (`ip`, `username`, `host`, `wazuh-rule`, `wazuh-alert-id`, `filename`).
> - Re-polling confirms `created=0` (two-layer deduplication via `state.json` and TheHive `alert-<id>` tag).

## 15. Clean-Checkout Reproduction & Phase 10 End-to-End Orchestrator

### Key Deliverables & Links
| Deliverable | Path |
| :--- | :--- |
| **Intentional Vulnerabilities Registry** | [docs/vulnerabilities.md](docs/vulnerabilities.md) |
| **CI/CD Secrets Contract** | [docs/ci-secrets-setup.md](docs/ci-secrets-setup.md) |
| **Custom Semgrep Rules** | [security/semgrep/rules.yml](security/semgrep/rules.yml) |
| **SonarQube Quality Gate Policy** | [security/sonar/quality-gate-policy.json](security/sonar/quality-gate-policy.json) |
| **Exported SOC Dashboards (NDJSON)** | [monitoring/elk/secops-soc-dashboards.ndjson](monitoring/elk/secops-soc-dashboards.ndjson) |
| **TheHive Case Template (`wazuh-alert`)** | [ir/thehive/case-templates/wazuh-alert.json](ir/thehive/case-templates/wazuh-alert.json) |
| **SOC Incident Response Runbook** | [docs/ir-procedure.md](docs/ir-procedure.md) |

### Local Lab Service Endpoints
| Service | Local URL | Credentials Location (Gitignored) |
| :--- | :--- | :--- |
| **Local Registry** | `http://127.0.0.1:5000/v2/` | None (lab-only, `127.0.0.1` bound) |
| **SonarQube** | `http://127.0.0.1:9000` | `sonar-admin.env` / `sonar-project.token` |
| **Wazuh / SOC Dashboards** | `https://127.0.0.1:8443` | `monitoring/wazuh/.env` (`admin`) |
| **Wazuh Indexer** | `https://127.0.0.1:9200` | `monitoring/wazuh/.env` (`admin`) |
| **TheHive 4** | `http://127.0.0.1:9001` | `ir/thehive/.env` (`analyst@secops.local` + API key) |

### Reproducing from a Clean Checkout (Phases 0–9)
```powershell
# 1. Network, kind cluster & local registry (Phases 0 & 5)
docker network create devsecops-net
kind create cluster --name devsecops-lab
docker network connect devsecops-net devsecops-lab-control-plane
powershell -ExecutionPolicy Bypass -File k8s/setup-local-registry.ps1

# 2. Deploy target app to Kubernetes (Phase 5)
powershell -ExecutionPolicy Bypass -File ci/build-image.ps1
powershell -ExecutionPolicy Bypass -File ci/deploy-k8s.ps1

# 3. Bootstrap & start Wazuh + agent + SOC Dashboards (Phases 6 & 7)
powershell -ExecutionPolicy Bypass -File monitoring/wazuh/setup-wazuh.ps1
docker compose -f monitoring/wazuh/docker-compose.yml up -d
powershell -ExecutionPolicy Bypass -File monitoring/wazuh/install-agent-kind.ps1
powershell -ExecutionPolicy Bypass -File monitoring/elk/build-dashboards.ps1

# 4. Bootstrap & start TheHive 4 (Phase 8)
powershell -ExecutionPolicy Bypass -File ir/thehive/setup-thehive.ps1 -InitConfigOnly
docker compose -f ir/thehive/docker-compose.yml up -d
powershell -ExecutionPolicy Bypass -File ir/thehive/setup-thehive.ps1

# 5. Run unified End-to-End Verification Orchestrator (Phase 10)
powershell -ExecutionPolicy Bypass -File ci/demo-e2e.ps1
# Add -IncludeSonarQube if SonarQube container is running
```
