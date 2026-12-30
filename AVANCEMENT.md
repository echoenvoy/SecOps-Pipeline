# Journal d'Avancement du Projet — DevSecOps CI/CD Platform

**École Hassania des Travaux Publics (EHTP)** — Casablanca  
**Cycle Ingénieur** : Génie Informatique  
**Auteur** : Amhidi Hamza  
**Projet** : Plateforme DevSecOps de Sécurité CI/CD, Orchestration et Supervision SOC (SAST, K8s, Wazuh, ELK, TheHive)  
**Dépôt GitHub** : [echoenvoy/SecOps-Pipeline](https://github.com/echoenvoy/SecOps-Pipeline)  
**Dernière mise à jour** : 28 Décembre 2026  

---

## Tableau de Bord Global des Phases

| Phase | Intitulé | Statut | Date de Réalisation |
| :---: | :--- | :---: | :---: |
| **Phase 0** | **Mise en place de l'environnement et du dépôt Git** | **TERMINÉ** | 30/09/2026 |
| **Phase 1** | **Application cible vulnérable et conteneurisation Docker** | **TERMINÉ** | 07/10/2026 |
| **Phase 2** | **Squelette du pipeline CI/CD** | **TERMINÉ** | 04/11/2026 |
| **Phase 3** | **Intégration SAST avec Semgrep** | **TERMINÉ** | 19/11/2026 |
| **Phase 4** | **Gate de qualité et sécurité avec SonarQube** | **TERMINÉ** | 23/12/2026 |
| **Phase 5** | **Build conteneurisé et déploiement Kubernetes** | **TERMINÉ** | 23/12/2026 |
| **Phase 6** | **Surveillance Runtime et HIDS avec Wazuh** | **TERMINÉ** | 24/12/2026 |
| **Phase 7** | **Centralisation des logs et tableaux de bord ELK** | **TERMINÉ** | 26/12/2026 |
| **Phase 8** | **Gestion d'incidents avec TheHive** | **TERMINÉ** | 27/12/2026 |
| **Phase 9** | **Automatisation Alert-to-Case (Optionnel)** | **TERMINÉ** | 28/12/2026 |
| **Phase 10**| Démonstration de bout en bout et rapport final | À venir | — |

---

## Détails des Réalisations par Phase

---

### Phase 0 — Environnement et Initialisation du Dépôt (30/09/2026)

#### 1. Objectif de la Phase
Préparer la machine hôte locale, vérifier la chaîne d'outils (Docker, Kubernetes, kubectl, Git), configurer le réseau conteneur dédié et établir l'arborescence complète du projet conformément aux spécifications techniques.

---

#### 2. Actions Réalisées en Détail

##### A. Diagnostic et Activation de l'Environnement Docker
- **Diagnostic initial** : Détection du client Docker (`v29.5.3`) et de Docker Compose (`v5.1.4`) sur l'hôte Windows avec sous-système WSL2 (`kali-linux` et `docker-desktop`). Le démon Docker était arrêté.
- **Démarrage du service** : Lancement de l'exécutable Docker Desktop (`C:\Program Files\Docker\Docker\Docker Desktop.exe`).
- **Validation** : Confirmation de la disponibilité du démon via `docker info` et `docker ps`.

##### B. Configuration du Réseau Conteneur Dédié
- **Création du réseau** : Création d'un réseau bridge Docker isolé nommé `devsecops-net` :
  ```powershell
  docker network create devsecops-net
  ```
- **Caractéristiques du réseau** :
  - Nom : `devsecops-net`
  - Driver : `bridge`
  - Sous-réseau alloué : `172.20.0.0/16`
  - Passerelle : `172.20.0.1`
- **Objectif** : Permettre aux futurs conteneurs (Registre local, Wazuh Manager, Elasticsearch/Logstash/Kibana, TheHive) de communiquer de façon isolée sans exposer inutilement leurs ports sur le réseau public.

##### C. Provisionnement du Cluster Kubernetes Local
- **Outil retenu** : `kind` (Kubernetes in Docker), aligné avec les recommandations du plan d'implémentation.
- **Installation** : Déploiement de `kind v0.33.0` via le gestionnaire de paquets Windows (`winget install --id Kubernetes.kind`).
- **Création du cluster** :
  ```powershell
  kind create cluster --name devsecops-lab
  ```
  - Téléchargement et extraction de l'image de nœud Kubernetes `kindest/node:v1.37.0`.
  - Démarrage et initialisation du plan de contrôle (`control-plane`).
  - Déploiement du CNI (Container Network Interface) et de la StorageClass locale.
  - Configuration automatique du contexte `kubectl` vers `kind-devsecops-lab`.
- **Raccordement réseau** : Connexion du conteneur de nœud Kubernetes au réseau `devsecops-net` :
  ```powershell
  docker network connect devsecops-net devsecops-lab-control-plane
  ```
  - Adresse IP assignée au cluster sur le réseau de sécurité : `172.20.0.2`.
- **Vérification du cluster** :
  - Commande : `kubectl get nodes -o wide`
  - Résultat : Nœud `devsecops-lab-control-plane` au statut **Ready**, version **v1.37.0**, runtime `containerd://2.3.4`.

##### D. Mise en Place de l'Arborescence du Projet
Création des répertoires modulaires avec conservation sous Git via `.gitkeep` :
- `app/` : Code source de la future application cible vulnérable.
- `docker/` : Recettes Dockerfile (images sécurisées, utilisateurs non-root).
- `k8s/` : Manifestes Kubernetes déclaratifs (Deployment, Service, ConfigMap/Secret).
- `ci/` : Définitions et configurations du pipeline CI/CD.
- `security/semgrep/` : Règles personnalisées et politiques de scan SAST Semgrep.
- `security/sonar/` : Configuration `sonar-project.properties` et Quality Gates.
- `monitoring/wazuh/` : Fichiers de configuration Wazuh (`ossec.conf`, règles FIM et détection d'intrusions).
- `monitoring/elk/` : Configurations Elasticsearch, Logstash/Filebeat et dashboards Kibana exportés.
- `ir/thehive/` : Modèles de cas d'incident (case templates), connecteurs et scripts d'intégration TheHive.
- `docs/` : Documentation d'architecture, inventaire des vulnérabilités et procédures SOC.
- `Documentation/` : Conservation des documents de spécification et du plan d'implémentation originaux (`specification document.pdf`, `implementation_plan.pdf`).

##### E. Fichiers de Configuration et Documentation du Dépôt
- **Fichier `.gitignore`** : Élaboration d'un ensemble complet de règles d'exclusion pour protéger le dépôt (secrets, tokens, fichiers `.env`, caches Python/Node, logs, rapports volumineux, `.scannerwork/`, etc.).
- **Fichier `README.md`** : Rédaction complète de la documentation générale du projet (présentation, schéma d'architecture du flux Shift-Left vers Shift-Right, tableau des technologies, arborescence et statut des jalons).

##### F. Gestion de Version Git et Synchronisation GitHub
- Synchronisation avec les derniers ajouts du dépôt distant `origin/main` via `git fetch` et `git rebase origin/main`.
- Validation du commit initial :
  ```text
  Commit : 2ea2cf1
  Message : feat: initialize phase 0 repository structure, environment and documentation
  ```
- Push réussi vers la branche `main` du dépôt GitHub : `https://github.com/echoenvoy/SecOps-Pipeline`.

---

#### 3. Points de Contrôle et Validation Technique (Checkpoints)

| Critère de validation | Commande de test | Résultat obtenu | Statut |
| :--- | :--- | :--- | :---: |
| **Disponibilité Docker** | `docker ps` | Démon actif, conteneurs opérationnels | **VALIDÉ** |
| **Isolation réseau** | `docker network ls` | Réseau `devsecops-net` présent (ID `0f95507f186d`) | **VALIDÉ** |
| **Santé du cluster K8s** | `kubectl get nodes` | `devsecops-lab-control-plane` en statut **Ready** | **VALIDÉ** |
| **API Kubernetes** | `kubectl cluster-info` | Control-plane joignable sur `https://127.0.0.1:65044` | **VALIDÉ** |
| **Statut du dépôt Git** | `git status` | Branche à jour avec `origin/main`, copie de travail propre | **VALIDÉ** |

---

#### 4. Prochaine Étape
- **Phase 1** : Conception et développement de l'application cible avec vulnérabilités intentionnelles documentées, conteneurisation et validation.

---

### Phase 1 — Application Cible et Conteneurisation Docker (07/10/2026)

#### 1. Objectif de la Phase
Concevoir, implémenter et conteneuriser une application web Python/Flask dotée d'un jeu de 5 vulnérabilités intentionnelles documentées (SQLi, XSS, Secret en dur, IDOR, Hash faible), émettant des logs d'authentification structurés pour la supervision Wazuh, et packagée dans un conteneur Docker durci avec utilisateur non-root.

---

#### 2. Actions Réalisées en Détail

##### A. Création de la Branche Git
- Création et basculement vers la branche de fonctionnalité dédiée conformément au workflow GitHub Flow :
  ```bash
  git checkout -b feat/phase-1-target-app
  ```

##### B. Implémentation de l'Application Cible (`app/`)
- **Dépendances (`app/requirements.txt`)** : `Flask==3.0.3`, `Werkzeug==3.0.3`, `requests==2.32.3`, `pytest==8.2.2`.
- **Configuration (`app/config.py`)** : Définition des clés secrètes et variables d'environnement (`SECRET_KEY`, `JWT_SECRET`, `API_KEY`).
- **Base de données (`app/database.py`)** :
  - Initialisation SQLite (`devsecops.db`) avec tables `users`, `notes`, et `audit_logs`.
  - Amorçage des comptes utilisateurs de test (`admin`, `alice`, `bob`) et de notes confidentielles.
  - Implémentation de la fonction de hachage vulnérable MD5 `hash_password_insecure()`.
- **Application Web & API REST (`app/app.py`)** :
  - Endpoints REST : `/health` (Healthcheck HTTP 200), `/api/login`, `/api/search`, `/api/greet`, `/api/notes/<id>`, `/api/hash`.
  - Interface utilisateur web (`app/templates/base.html`, `login.html`, `index.html`) pour les tests visuels.
  - Générateur d'événements de journalisation structurée `log_auth_event()` produisant des logs JSON (`[AUTH_SUCCESS]`, `[AUTH_FAILURE]`) indispensables pour les futures règles de détection d'attaques brute-force sous Wazuh (Phase 6).

##### C. Jeu de Vulnérabilités Intentionnelles (`docs/vulnerabilities.md`)
Documentation rigoureuse des 5 failles selon les standards OWASP Top 10 et CWE :
1. **VULN-01 (SQL Injection)** : Concaténation de chaîne brute dans les requêtes de recherche et d'authentification (`SELECT ... WHERE username = '{username}'`). Exploitable via `' OR 1=1 --`.
2. **VULN-02 (Reflected XSS)** : Utilisation de `render_template_string` dynamique et du filtre Jinja2 `| safe` sans neutralisation des balises HTML/JS.
3. **VULN-03 (Hard-coded Secret / Token)** : Présence de jetons secrets et d'API keys en clair dans `app/config.py`.
4. **VULN-04 (IDOR - Insecure Direct Object Reference)** : Récupération de notes privées sans vérification de session ou d'appartenance utilisateur sur `/api/notes/<id>`.
5. **VULN-05 (Weak Cryptographic Hash)** : Recours à l'algorithme MD5 pour le hachage des mots de passe.

##### D. Conteneurisation Docker Durcie (`docker/Dockerfile`)
- Image de base minimale et épinglée : `python:3.12-slim`.
- Sécurité en profondeur :
  - Création d'un utilisateur système non privilégié `appuser` (UID 1000).
  - Installation sans cache avec `--no-cache-dir`.
  - Attribution des droits de propriété sur `/app` à `appuser`.
  - Instruction `USER appuser` pour interdire l'exécution en tant que root.
  - Sonde de santé intégrée (`HEALTHCHECK` via `urllib.request` sur `/health`).
- Fichier `.dockerignore` configuré pour exclure dépôts, caches, et fichiers sensibles du contexte de build.

##### E. Validation Automatisée et Tests dans le Conteneur
- Build de l'image :
  ```bash
  docker build -t target-app:dev -f docker/Dockerfile .
  ```
- Démarrage sur le réseau sécurisé `devsecops-net` :
  ```bash
  docker run -d --name target-app -p 8080:8080 --network devsecops-net target-app:dev
  ```
- Exécution de la suite de tests automatisée `tests/test_endpoints.py` directement au sein du conteneur :
  - Test 1 (Healthcheck) : `status: UP` (HTTP 200) $\rightarrow$ **PASS**
  - Test 2 (SQLi Auth Bypass) : Bypass réussi avec `' --` $\rightarrow$ **PASS**
  - Test 3 (SQLi Search) : Extraction de 3 enregistrements via injection SQL $\rightarrow$ **PASS**
  - Test 4 (Reflected XSS) : Injection de payload script reflétée non échappée $\rightarrow$ **PASS**
  - Test 5 (IDOR) : Note confidentielle de Bob récupérée sans droits $\rightarrow$ **PASS**
  - Test 6 (Weak Crypto) : Hachage MD5 (32 caractères hex) vérifié $\rightarrow$ **PASS**
  - Test 7 (Télémétrie Wazuh) : Code 401 et émission du log `[AUTH_FAILURE]` $\rightarrow$ **PASS**
  - Vérification utilisateur : `docker exec target-app whoami` renvoie `appuser` $\rightarrow$ **PASS**

---

#### 3. Points de Contrôle et Validation Technique (Checkpoints)

| Critère de validation | Commande de test | Résultat obtenu | Statut |
| :--- | :--- | :--- | :---: |
| **Démarrage conteneur** | `docker ps --filter name=target-app` | Conteneur actif (`Up (healthy)`) | **VALIDÉ** |
| **Privilèges non-root** | `docker exec target-app whoami` | Utilisateur `appuser` (UID 1000) | **VALIDÉ** |
| **Sonde Healthcheck** | `GET /health` | HTTP 200 `{"status": "UP"}` | **VALIDÉ** |
| **Déclenchement SQLi** | `POST /api/login` & `GET /api/search` | Bypass d'auth et extraction de données | **VALIDÉ** |
| **Déclenchement XSS** | `GET /api/greet?name=<script>...` | Payload reflété sans échappement | **VALIDÉ** |
| **Déclenchement IDOR** | `GET /api/notes/2` | Note d'un tiers accessible sans contrôle | **VALIDÉ** |
| **Télémétrie brute-force** | `docker logs target-app` | Événements `[AUTH_FAILURE]` en JSON | **VALIDÉ** |
| **Documentation failles** | `docs/vulnerabilities.md` | Matrice complète avec PoCs | **VALIDÉ** |

---

#### 4. Prochaine Étape
- **Phase 2** : Mise en place du squelette de pipeline CI/CD multi-étapes.

---

### Phase 2 — Squelette du Pipeline CI/CD (04/11/2026)

#### 1. Objectif de la Phase
Construire et valider l'ossature du pipeline CI/CD automatisé à 4 étapes ordonnées (`sast` -> `quality-gate` -> `build` -> `deploy`) afin d'accueillir les outils d'analyse statique de sécurité, le quality gate, le build de conteneur et le déploiement sur Kubernetes.

---

#### 2. Actions Réalisées en Détail

##### A. Création de la Branche Git
- Création et basculement vers la branche de fonctionnalité dédiée conformément au workflow GitHub Flow :
  ```bash
  git checkout -b feat/phase-2-ci-cd-pipeline-skeleton
  ```

##### B. Définition du Pipeline GitHub Actions (`.github/workflows/devsecops-pipeline.yml`)
- Définition d'un workflow automatisé déclenché sur tout push ou pull request.
- Implémentation des 4 étapes ordonnées avec dépendances strictes (`needs: [...]`) :
  1. **Stage 1 (SAST)** : Exécution de l'analyse statique du code (placeholder Semgrep).
  2. **Stage 2 (Quality Gate)** : Vérification de la qualité du code et des règles de sécurité (placeholder SonarQube Scanner CLI, dépend de `sast`).
  3. **Stage 3 (Build)** : Construction de l'image de conteneur Docker avec tagging par commit SHA (dépend de `quality-gate`).
  4. **Stage 4 (Deploy)** : Déploiement des manifestes Kubernetes sur le cluster (dépend de `build`).

##### C. Squelette Générique Déclaratif (`ci/pipeline-skeleton.yml`)
- Création du manifeste de pipeline déclaratif conforme à l'Annexe A du document de spécification (support multi-runner / GitLab CI / simulation locale).

##### D. Simulateur et Testeur Local de Pipeline (`ci/simulate-pipeline.ps1`)
- Développement d'un script PowerShell permettant d'émuler l'exécution du pipeline de bout en bout en local.
- Validation de l'ordonnancement strict des étapes et du mécanisme de blocage (gating) :
  - Exécution nominale : Les 4 étapes s'exécutent avec succès dans l'ordre (statut **GREEN**).
  - Test de blocage : Une anomalie à l'étape SAST (`-FailOnSast`) interrompt immédiatement le pipeline et empêche les étapes suivantes de s'exécuter (principe du Shift-Left).

##### E. Guide de Gestion des Secrets du Pipeline (`docs/ci-secrets-setup.md`)
- Rédaction d'un guide détaillant les secrets requis pour les phases suivantes (`SONAR_TOKEN`, `SONAR_HOST_URL`, `DOCKER_REGISTRY_USER`, `DOCKER_REGISTRY_PASSWORD`, `KUBECONFIG`).
- Application du principe de sécurité : aucun secret en clair dans le dépôt Git.

---

#### 3. Points de Contrôle et Validation Technique (Checkpoints)

| Critère de validation | Commande de test | Résultat obtenu | Statut |
| :--- | :--- | :--- | :---: |
| **Fichier Workflow GitHub** | `.github/workflows/devsecops-pipeline.yml` | Fichier syntaxiquement valide avec 4 jobs ordonnés | **VALIDÉ** |
| **Squelette multi-runner** | `ci/pipeline-skeleton.yml` | Défini selon la spécification | **VALIDÉ** |
| **Exécution nominale** | `powershell ci/simulate-pipeline.ps1` | Les 4 étapes s'exécutent dans l'ordre (statut GREEN) | **VALIDÉ** |
| **Gating de sécurité** | `powershell ci/simulate-pipeline.ps1 -FailOnSast` | Arrêt immédiat dès l'étape 1 en cas d'échec SAST | **VALIDÉ** |
| **Isolation des secrets** | `docs/ci-secrets-setup.md` | Contrat de variables défini sans secrets commis | **VALIDÉ** |

---

#### 4. Prochaine Étape
- **Phase 3 — Intégration SAST avec Semgrep** : Remplacement du placeholder SAST par l'analyse réelle du code source (`semgrep --config p/owasp-top-ten`), blocage du pipeline sur les vulnérabilités identifiées en Phase 1 (SQLi, XSS, Secret en dur) et export des rapports JSON/SARIF.



---

### Phase 3 — Intégration SAST avec Semgrep (19/11/2026)

#### 1. Objectif de la Phase
Remplacer le placeholder SAST du pipeline CI/CD par l'analyse statique réelle du code source à l'aide de l'outil **Semgrep**, détecter l'intégralité des vulnérabilités documentées lors de la Phase 1 (SQLi, XSS, Secret en dur, IDOR, Hash MD5 faible), générer des rapports structurés (JSON et SARIF), faire échouer le pipeline (exit code 1) en cas de détection d'anomalies de sévérité haute, et démontrer la complétude du premier demi-scénario (avant/après : blocage du code vulnérable et passage du code remédié).

---

#### 2. Actions Réalisées en Détail

##### A. Création de la Branche Git
- Création et basculement vers la branche dédiée conformément au workflow GitHub Flow :
  ```bash
  git checkout -b feat/phase-3-sast-semgrep
  ```

##### B. Installation et Configuration de Semgrep CLI
- Installation native du moteur d'analyse statique sous Python 3.10 :
  ```bash
  pip install semgrep
  ```
- Validation de la version installée : `semgrep --version` -> `1.186.0`.

##### C. Élaboration des Règles Semgrep Personnalisées (`security/semgrep/rules.yml`)
Pour compléter les règles de registre public (`p/owasp-top-ten`), rédaction d'un ensemble de règles personnalisées sur mesure couvrant 100% de l'inventaire des failles de `app/` :
1. **`custom-sqli-formatted-query`** (`CWE-89` / `A03:2021 – Injection`) : Détecte les f-strings, `%` et `.format()` non paramétrés passés dans `cursor.execute()`. (4 occurrences détectées dans `app/app.py`).
2. **`custom-xss-render-template-string`** (`CWE-79` / `A03:2021 – Injection`) : Détecte les chaînes dynamiques utilisateur passées directement à `render_template_string()` sans auto-échappement. (1 occurrence détectée dans `app/app.py`).
3. **`custom-hardcoded-secret`** (`CWE-798` / `A07:2021 – Auth Failures`) : Détecte les clés secrètes et jetons codés en dur (`SECRET_KEY`, `JWT_SECRET`, `API_KEY`) dans la configuration. (3 occurrences détectées dans `app/config.py`).
4. **`custom-idor-unvalidated-access`** (`CWE-639` / `A01:2021 – Broken Access Control`) : Détecte la récupération directe de notes privées sans vérification de la session utilisateur. (1 occurrence détectée dans `app/app.py`).
5. **`custom-weak-hash-md5`** (`CWE-327` / `CWE-328` / `A02:2021 – Cryptographic Failures`) : Détecte les appels à `hashlib.md5()` ou `hash_password_insecure()`. (7 occurrences détectées dans `app/database.py` et `app/app.py`).
- **Total des détections** : 16 findings bloquants (15 ERROR, 1 WARNING) avec 100% de couverture de l'inventaire `docs/vulnerabilities.md`.

##### D. Développement du Script d'Exécution et Rapportage SAST (`ci/run-sast.ps1`)
- Exécution automatisée de Semgrep avec les configurations combinées (`p/owasp-top-ten` + `security/semgrep/rules.yml`).
- Exportation double format :
  - `reports/semgrep.json` : Format JSON complet pour l'analyse programmatique et le parsing.
  - `reports/semgrep.sarif` : Format SARIF conforme pour l'intégration aux outils de sécurité GitHub Code Scanning.
- Génération d'un résumé exécutif coloré en console détaillant chaque vulnérabilité identifiée, son emplacement exact (fichier et ligne) et sa sévérité.
- Application d'une politique de sécurité stricte : arrêt avec code d'erreur `1` dès lors qu'une vulnérabilité de niveau ERROR est détectée.

##### E. Intégration dans le Pipeline CI/CD
1. **Pipeline GitHub Actions (`.github/workflows/devsecops-pipeline.yml`)** :
   - Mise à jour du job `sast` pour installer Semgrep via l'étape Python, lancer l'analyse avec `--error` et téléverser les rapports sous forme d'artefacts GitHub Actions (`actions/upload-artifact@v4`).
2. **Squelette Déclaratif (`ci/pipeline-skeleton.yml`)** :
   - Mise à jour de l'étape `sast` avec l'image `returntocorp/semgrep:latest` et la commande d'analyse avec gating.
3. **Simulateur de Pipeline Local (`ci/simulate-pipeline.ps1`)** :
   - Ajout du commutateur `-RealSast` permettant d'exécuter la véritable analyse Semgrep en local et de vérifier le comportement de blocage immédiat du pipeline.

##### F. Démonstration Before / After du Quality Gate (`ci/verify-sast-gates.ps1`)
- Création d'une version de référence saine (`app_remediated/`) appliquant les contre-mesures recommandées : requêtes paramétrées avec placeholders `?`, injection de variables d'environnement (`os.environ.get()`), auto-échappement Jinja2, validation de propriété de session et hachage sécurisé SHA-256 salé.
- Mise en place d'un harnais d'orchestration (`ci/verify-sast-gates.ps1`) validant les deux scénarios :
  - **Scénario 1 (Avant / Code Vulnérable `app/`)** : Exit code `1` -> Gate de sécurité activé, pipeline interrompu au Stage 1 (**GATE ENFORCED / BLOCKED**).
  - **Scénario 2 (Après / Code Remédié `app_remediated/`)** : Exit code `0` -> 0 anomalie, pipeline poursuivant son cours sur les 4 étapes avec succès (**PIPELINE PASSED / GREEN**).

---

#### 3. Points de Contrôle et Validation Technique (Checkpoints)

| Critère de validation | Commande de test | Résultat obtenu | Statut |
| :--- | :--- | :--- | :---: |
| **Disponibilité Semgrep** | `semgrep --version` | Version `1.186.0` opérationnelle | **VALIDÉ** |
| **Couverture des failles Phase 1** | `semgrep scan --config security/semgrep/rules.yml app/` | 16 détections (100% des vulnérabilités cibles identifiées) | **VALIDÉ** |
| **Génération des rapports** | `Test-Path reports/semgrep.json`, `reports/semgrep.sarif` | Rapports JSON (11.5 KB) et SARIF (16.1 KB) générés | **VALIDÉ** |
| **Blocage du pipeline (Shift-Left)** | `powershell ci/simulate-pipeline.ps1 -RealSast -TargetDir app` | Arrêt immédiat à l'Étape 1 (Exit code 1) | **VALIDÉ** |
| **Passage sur code remédié** | `powershell ci/simulate-pipeline.ps1 -RealSast -TargetDir app_remediated` | Les 4 étapes s'exécutent avec succès (Statut GREEN, Exit code 0) | **VALIDÉ** |
| **Harnais Avant / Après** | `powershell ci/verify-sast-gates.ps1` | Validation automatisée des scénarios 1 & 2 validée avec succès | **VALIDÉ** |

---

#### 4. Prochaine Étape
- **Phase 4 — Quality Gate et Sécurité avec SonarQube** : Déploiement local de SonarQube Community Edition via Docker Compose, configuration de `sonar-project.properties`, définition des conditions de Quality Gate (couverture, dette technique, hotspots de sécurité) et intégration au Stage 2 du pipeline.


---

### Phase 4 — Gate de Qualité et Sécurité avec SonarQube (23/12/2026)

#### 1. Objectif de la Phase
Déployer **SonarQube Community Build** localement sur le réseau sécurisé `devsecops-net`, définir une **Quality Gate** stricte (`SecOps-Strict`), configurer `sonar-project.properties`, remplacer le placeholder de l'Étape 2 (`quality-gate`) du pipeline CI/CD par le scanner réel (`sonarsource/sonar-scanner-cli`) avec `-Dsonar.qualitygate.wait=true`, et démontrer le blocage du code vulnérable (`app/`) suivi du passage du code remédié (`app_remediated/`).

---

#### 2. Actions Réalisées en Détail

##### A. Création de la Branche Git
- Création et basculement vers la branche dédiée liée à l'Issue GitHub **#8** :
  ```bash
  git checkout -b feat/phase-4-sonarqube-quality-gate
  ```

##### B. Déploiement de SonarQube Community Build (`security/sonar/docker-compose.yml`)
- Déploiement via Docker Compose connecté au réseau externe `devsecops-net` (port exposé uniquement sur `127.0.0.1:9000` pour l'isolation du lab).
- Activation de `SONAR_ES_BOOTSTRAP_CHECKS_DISABLE=true` et réglage JVM adapté au lab local.
- Volumes persistants (`sonarqube_data`, `sonarqube_extensions`, `sonarqube_logs`) et sonde de santé (`/api/system/status`).
- Version opérationnelle : **SonarQube Community Build `26.12.0.136340`** (conteneur `healthy`).

##### C. Configuration du Projet & Politique Quality Gate
- **`sonar-project.properties`** à la racine du dépôt (`sonar.projectKey=target-app`, `sonar.sources=app`, `sonar.python.version=3.12`, exclusions propres).
- **`security/sonar/quality-gate-policy.json`** définissant la Quality Gate **`SecOps-Strict`** (sur le code global) :
  - `vulnerabilities > 0` -> Échec
  - `bugs > 0` -> Échec
  - `security_hotspots_reviewed < 100` -> Échec
  - `sqale_rating > A`, `reliability_rating > A`, `security_rating > A` -> Échec
- **`security/sonar/setup-sonarqube.ps1`** (bootstrap idempotent via API REST) :
  - Rotation du mot de passe `admin` par défaut (enregistré localement dans `sonar-admin.env`, ignoré par Git).
  - Création et liaison de la Quality Gate `SecOps-Strict` aux projets `target-app` et `target-app-remediated`.
  - Génération d'un token `GLOBAL_ANALYSIS_TOKEN` (`secops-pipeline-token`) stocké dans `sonar-project.token` (ignoré par Git).

##### D. Intégration au Pipeline CI/CD & Scripts Locaux
1. **`ci/run-quality-gate.ps1`** : Exécute `sonarsource/sonar-scanner-cli:latest` (CLI `8.5.0.16571`) sur `devsecops-net` avec `-Dsonar.qualitygate.wait=true`, interroge l'API REST pour afficher la synthèse (métriques, conditions, issues, hotspots), exporte `reports/sonarqube-<projectKey>.json` (ignoré par Git), et retourne exit code `1` en cas d'échec.
2. **`.github/workflows/devsecops-pipeline.yml`** : Remplacement du placeholder Stage 2 par l'exécution réelle du scanner Docker avec les secrets `SONAR_TOKEN` et `SONAR_HOST_URL`.
3. **`ci/pipeline-skeleton.yml`** : Mise à jour de l'étape `quality-gate` avec `sonarsource/sonar-scanner-cli:latest` et `-Dsonar.token=$SONAR_TOKEN`.
4. **`ci/simulate-pipeline.ps1`** : Ajout du flag `-RealQualityGate`.
5. **`ci/verify-quality-gates.ps1`** : Harnais automatisé Avant / Après pour la Phase 4.
6. **`.gitignore`** : Ajout de `sonar-admin.env`, `reports/*.json` et `reports/*.sarif`.

##### E. Complémentarité Semgrep / SonarQube (Découverte Réelle)
- Sur la version initiale de `app_remediated/`, **SonarQube a détecté une vulnérabilité critique supplémentaire non signalée par Semgrep** : `python:S4502` (*protection CSRF absente sur l'application Flask*).
- Correction appliquée dans `app_remediated/app.py` et `app_remediated/config.py` via `CSRFProtect(app)` (`WTF_CSRF_ENABLED = True`), permettant de valider la Quality Gate avec **0 vulnérabilité, 0 bug, 0 code smell et notes A**.

---

#### 3. Résultats de Validation Technique (Checkpoints)

| Scénario / Critère | Cible / Commande | Résultat Obtenu | Statut |
| :--- | :--- | :--- | :---: |
| **Serveur SonarQube** | `docker ps --filter name=sonarqube` | `Up (healthy)` — v`26.12.0.136340` sur `127.0.0.1:9000` | **VALIDÉ** |
| **Durcissement admin** | `/api/authentication/validate` (`admin:admin`) | `valid: false` (mot de passe par défaut remplacé) | **VALIDÉ** |
| **Scénario 1 (Avant / Vulnérable)** | `target-app` (`app/`) | **ERROR** — 2 vulnérabilités (`python:S4790` MD5, `python:S4502` CSRF), 5 bugs, 4 code smells -> Exit code `1` (bloqué Stage 2) | **VALIDÉ** |
| **Scénario 2 (Après / Remédié)** | `target-app-remediated` (`app_remediated/`) | **OK** — 0 vulnérabilité, 0 bug, 0 code smell, notes A/A/A -> Exit code `0` (GREEN) | **VALIDÉ** |
| **Harnais Avant / Après Phase 4** | `powershell ci/verify-quality-gates.ps1` | Scénario 1 bloqué (`[PASS]`), Scénario 2 GREEN (`[PASS]`) | **VALIDÉ** |
| **Isolation des secrets** | `git status` | `sonar-project.token`, `sonar-admin.env` et `reports/*.json` ignorés par Git | **VALIDÉ** |

---

#### 4. Prochaine Étape
- **Phase 5 — Build Conteneurisé et Déploiement Kubernetes** (Issue **#9**) : Déploiement du registre local (`localhost:5000`), implémentation des Stages 3 (`build`) et 4 (`deploy`), manifestes Kubernetes (`k8s/`), et déploiement automatisé sur `kind-devsecops-lab`.


---

### Phase 5 — Build Conteneurisé et Déploiement Kubernetes (23/12/2026)

#### 1. Objectif de la Phase
Mettre en place un registre de conteneurs local (`localhost:5000`), configurer le cluster `kind-devsecops-lab` pour y récupérer les images, rédiger les manifestes Kubernetes durcis sous `k8s/`, et remplacer les placeholders des **Stages 3 (`build`) et 4 (`deploy`)** du pipeline CI/CD par le build/tag/push réel et le déploiement automatisé.

---

#### 2. Actions Réalisées en Détail

##### A. Branche Git & Registre Local (`docker/docker-compose.registry.yml`, `k8s/setup-local-registry.ps1`)
- Création de la branche `feat/phase-5-k8s-deployment` liée à l'Issue GitHub **#9**.
- Déploiement de `registry:2` (conteneur `registry`) raccordé au réseau isolé `devsecops-net` et exposé localement sur `127.0.0.1:5000` avec volume persistant `registry_data`.
- Configuration de `containerd` sur le nœud `devsecops-lab-control-plane` (`/etc/containerd/certs.d/localhost:5000/hosts.toml` -> `http://registry:5000`) et publication du ConfigMap standard `kube-public/local-registry-hosting`.

##### B. Manifestes Kubernetes Déclaratifs (`k8s/`)
- **`k8s/namespace.yaml`** : Namespace dédié `devsecops-app` isolant l'application cible des futurs namespaces SOC.
- **`k8s/configmap.yaml`** : Configuration non sensible (`HOST`, `PORT`, `DATABASE_PATH=/app/data/devsecops.db`, `PYTHONUNBUFFERED`).
- **`k8s/secret.yaml.example`** : Modèle documentaire uniquement (aucun secret commis ; `k8s/secret.yaml` ajouté au `.gitignore`). Le Secret `target-app-secret` est généré dynamiquement à l'exécution par `ci/deploy-k8s.ps1`.
- **`k8s/deployment.yaml`** : 2 réplicas, `securityContext` durci (`runAsNonRoot: true`, `runAsUser: 1000`, `allowPrivilegeEscalation: false`, `capabilities.drop: ["ALL"]`, `seccompProfile: RuntimeDefault`), volume `emptyDir` sur `/app/data`, requêtes/limites CPU/mémoire, et sondes `readinessProbe` / `livenessProbe` sur `GET /health`.
- **`k8s/service.yaml`** : Service interne `ClusterIP` exposant le port `80` vers `targetPort: 8080`.

##### C. Scripts d'Exécution & Intégration Pipeline CI/CD
1. **`ci/build-image.ps1`** : Construit `docker/Dockerfile`, tague `localhost:5000/target-app:<short-sha>` et `:latest`, vérifie l'exécution non-root (`appuser` / UID `1000`), pousse vers le registre local et liste les tags publiés.
2. **`ci/deploy-k8s.ps1`** : Applique `k8s/`, crée le Secret `target-app-secret` avec des valeurs aléatoires si absent, épingle l'image sur `<short-sha>` via `kubectl set image`, attend `kubectl rollout status`, vérifie l'UID du pod et interroge `http://target-app.devsecops-app.svc.cluster.local/health`.
3. **`.github/workflows/devsecops-pipeline.yml`** : Remplacement des placeholders Stage 3 (`docker build` + contrôle non-root + push conditionnel si les secrets du registre sont définis) et Stage 4 (`kubectl apply`, `set image`, `rollout status` via secret `KUBECONFIG`).
4. **`ci/pipeline-skeleton.yml`** & **`ci/simulate-pipeline.ps1`** : Mise à jour des étapes 3 & 4 et ajout des flags `-RealBuild` et `-RealDeploy`.

---

#### 3. Résultats de Validation Technique (Checkpoints)

| Critère de validation | Commande / Cible | Résultat Obtenu | Statut |
| :--- | :--- | :--- | :---: |
| **Registre local** | `GET http://127.0.0.1:5000/v2/target-app/tags/list` | `tags: ["latest", "dd0366e"]` sur `devsecops-net` | **VALIDÉ** |
| **Nœud Kubernetes kind** | `kubectl get nodes` | `devsecops-lab-control-plane` (`Ready`, `v1.37.0`) | **VALIDÉ** |
| **Build non-root** | `docker inspect` & `docker run --entrypoint id` | `USER appuser` (`uid=1000(appuser)`) | **VALIDÉ** |
| **Rollout Kubernetes** | `kubectl -n devsecops-app rollout status deploy/target-app` | `2/2` réplicas `Running` & `Ready` | **VALIDÉ** |
| **Sécurité du pod** | `kubectl -n devsecops-app exec <pod> -- id` | `uid=1000(appuser) gid=1000(appuser)` | **VALIDÉ** |
| **Sonde ClusterIP `/health`** | `http://target-app.devsecops-app.svc.cluster.local/health` | `{"service":"target-app","status":"UP","version":"1.0.0"}` | **VALIDÉ** |

---

#### 4. Prochaine Étape
- **Phase 6 — Surveillance Runtime et HIDS avec Wazuh** (Issue **#10**) : Déploiement de Wazuh Manager/Indexer/Dashboard sur `devsecops-net`, enregistrement des agents, activation du FIM sur les fichiers sensibles et création de règles personnalisées pour détecter les attaques brute-force (`[AUTH_FAILURE]`) et accès IDOR.


---

### Phase 6 — Surveillance Runtime et HIDS avec Wazuh (24/12/2026)

#### 1. Objectif de la Phase
Déployer la stack **Wazuh v4.9.0** (`wazuh.indexer`, `wazuh.manager`, `wazuh.dashboard`) sur le réseau isolé `devsecops-net`, enregistrer un agent réel sur le nœud Kubernetes `devsecops-lab-control-plane`, activer le **FIM** temps réel sur les fichiers sensibles (`/etc` et `/etc/secops-app/config.py`), créer des décodeurs/règles personnalisés (brute force, IDOR, SQLi, FIM) et vérifier la génération d'alertes dans `/var/ossec/logs/alerts/alerts.json`.

---

#### 2. Actions Réalisées en Détail

##### A. Branche Git & Gestion des Ressources
- Création de la branche `feat/phase-6-wazuh-monitoring` liée à l'Issue GitHub **#10**.
- Arrêt temporaire de `sonarqube` (volumes préservés) conformément à la mitigation du document de spécification (Tableau 7 : exécution séquentielle sur lab portable) afin de libérer ~2,4 Go de RAM.

##### B. Déploiement Wazuh v4.9.0 (`monitoring/wazuh/`)
- **`monitoring/wazuh/docker-compose.yml`** : `wazuh.indexer`, `wazuh.manager`, `wazuh.dashboard` (v`4.9.0`) sur `devsecops-net`, exposés uniquement sur `127.0.0.1` (`8443` dashboard, `9200` indexer, `55000` API, `1514`/`1515` agents). Heap JVM de l'indexer réglé à `-Xms768m -Xmx768m` et `vulnerability-detection` désactivé par défaut pour préserver la RAM/disque du lab.
- **`monitoring/wazuh/setup-wazuh.ps1`** : Génère de façon idempotente uniquement des fichiers ignorés par Git (`monitoring/wazuh/.env`, `internal_users.yml` avec hashes bcrypt, `wazuh.yml` et certificats TLS via `wazuh/wazuh-certs-generator:0.0.2`).
- **Modèles propres commis** : `certs.yml`, `wazuh.indexer.yml`, `opensearch_dashboards.yml`, `wazuh_manager.conf`, `internal_users.yml.example`, `wazuh.yml.example`.

##### C. Décodeurs & Règles Personnalisés (`local_decoder.xml`, `local_rules.xml`)
- Décodeurs **PCRE2** compatibles logs applicatifs et logs Kubernetes CRI :
  - `secops-app-auth` (`[AUTH_FAILURE]` / `[AUTH_SUCCESS]` -> `event_type`, `dstuser`, `srcip`, `details`).
  - `secops-app-note` (`[NOTE_ACCESS]` -> `note_id`, `srcip`, `is_private`, `owner_id`).
- Règles personnalisées (ID `100100–100120`) mappées MITRE ATT&CK :
  - `100100` (Niveau 3) : Succès d'authentification.
  - `100101` (Niveau 5, `T1110`) : Échec d'authentification unitaire.
  - **`100102` (Niveau 12, `T1110.001`)** : **Attaque Brute-Force** (5+ échecs en 60s depuis la même IP).
  - `100103` (Niveau 10, `T1190`) : Tentative d'injection SQL détectée dans les logs d'auth.
  - `100110` (Niveau 4) : Accès unitaire à une note (`[NOTE_ACCESS]`).
  - **`100111` (Niveau 10, `T1087`)** : **Énumération IDOR-like** (5+ accès notes en 60s depuis la même IP).
  - **`100120` (Niveau 12, `T1565.001`)** : **Violation FIM critique** sur `config.py`.
- Ajout de la télémétrie `logger.info("[NOTE_ACCESS] ...")` dans `app/app.py` (`api_get_note`).

##### D. Enrôlement de l'Agent & FIM (`monitoring/wazuh/install-agent-kind.ps1`)
- Installation de `wazuh-agent 4.9.0-1` (avec `lsb-release`) directement sur le nœud Kubernetes `devsecops-lab-control-plane` (`ID: 001`, nom `kind-devsecops-node`, statut **`Active`**).
- Surveillance **FIM temps réel** (`realtime="yes" report_changes="yes"`) sur `/etc/secops-app` (copie de `config.py`), `/etc/kubernetes/manifests` et `/etc`.
- Collecte des logs des pods Kubernetes (`/var/log/pods/devsecops-app_target-app-*/target-app/*.log`) et `/var/log/secops-target-app.log`.

---

#### 3. Résultats de Validation Technique (Checkpoints)

| Critère / Scénario | Commande / Règle | Résultat Obtenu | Statut |
| :--- | :--- | :--- | :---: |
| **Syntaxe décodeurs/règles** | `wazuh-analysisd -t` & `wazuh-logtest` | Exit code `0`; `100101` (Lvl 5) & `100110` (Lvl 4) validés | **VALIDÉ** |
| **Agent enrôlé** | `/var/ossec/bin/agent_control -l` | `ID: 001`, `kind-devsecops-node` — **`Active`** | **VALIDÉ** |
| **Attaque Brute-Force** | `simulate-attacks.ps1` -> **Règle `100102`** | Alerte **Niveau 12** générée dans `alerts.json` | **VALIDÉ** |
| **Énumération IDOR** | `simulate-attacks.ps1` -> **Règle `100111`** | Alerte **Niveau 10** générée dans `alerts.json` | **VALIDÉ** |
| **Violation FIM temps réel** | Modification `/etc/secops-app/config.py` -> **Règle `100120`** | Alerte **Niveau 12** générée en ~2s (fichier restauré ensuite) | **VALIDÉ** |
| **Isolation des secrets/certs** | `git check-ignore -v` | `.env`, `certs/`, `internal_users.yml`, `wazuh.yml` ignorés | **VALIDÉ** |

---

#### 4. Prochaine Étape
- **Phase 7 — Centralisation des Logs et Tableaux de Bord Elastic Stack (ELK)** (Issue **#11**) : Vérification/enrichissement des index `wazuh-alerts-*`, construction de tableaux de bord SOC (volume par sévérité, top 10 règles, table IP sources/échecs d'auth) et export NDJSON dans `monitoring/elk/`.


---

### Phase 7 — Centralisation des Logs et Tableaux de Bord Elastic Stack (ELK) (26/12/2026)

#### 1. Objectif de la Phase
Centraliser les alertes de sécurité Wazuh (`wazuh-alerts-*`) et les logs applicatifs Kubernetes (`app-logs-*`) dans l'indexer compatible Elasticsearch/OpenSearch (`https://127.0.0.1:9200`), construire des tableaux de bord SOC complets dans OpenSearch Dashboards / Kibana (`https://127.0.0.1:8443`), les exporter en **NDJSON** sous contrôle de version (`monitoring/elk/`), et mesurer la latence de détection bout-en-bout.

---

#### 2. Actions Réalisées en Détail

##### A. Branche Git & Architecture Légère (Implementation Plan Phase 7, Option 1)
- Création de la branche `feat/phase-7-elk-dashboards` liée à l'Issue GitHub **#11**.
- Réutilisation de l'indexer et du dashboard intégrés à Wazuh v4.9.0 (**OpenSearch / OpenSearch Dashboards `2.13.0`**, API Elasticsearch/Kibana compatible) conformément à l'étape 1 du plan d'implémentation — évitant de doubler l'empreinte RAM sur un lab portable de 16 Go.

##### B. Collecte des Logs Applicatifs (`app-logs-*`)
- **`monitoring/elk/ship-app-logs.py`** : Script léger (stdlib Python uniquement, sans conteneur additionnel) extrayant les logs des pods Kubernetes `target-app`, les parsant en JSON structuré (`@timestamp`, `event_type`, `user`, `ip`, `note_id`, `kubernetes.pod`) et les indexant de façon idempotente dans `app-logs-YYYY.MM.DD` avec template `_index_template/secops-app-logs` (`number_of_replicas: 0`).
- **`monitoring/elk/filebeat-app-logs.yml`** : Configuration Filebeat de référence pour déploiement Kubernetes/production multi-nœuds.

##### C. Index Patterns, Saved Searches & Tableaux de Bord SOC (`monitoring/elk/build-dashboards.ps1`)
Importés via `/api/saved_objects/_import?overwrite=true` puis exportés en **NDJSON** canonique dans **`monitoring/elk/secops-soc-dashboards.ndjson`** (11 lignes / 10 objets) :
- **Index patterns** : `wazuh-alerts-*` (`timestamp`) et `app-logs-*` (`@timestamp`).
- **Saved searches (Discover)** :
  - `SecOps — High-Severity Alerts (level >= 10)`
  - `SecOps — Authentication Failures`
- **Visualisations (5 panneaux)** :
  1. `SecOps — Total Security Alerts` (KPI metric)
  2. `SecOps — Alert Volume Over Time by Rule Level` (histogramme empilé)
  3. `SecOps — Top 10 Rule IDs & Descriptions` (barres horizontales)
  4. `SecOps — Auth Failures by Source IP & Agent` (tableau IP source / hôte / utilisateur)
  5. `SecOps — MITRE ATT&CK Tactics Distribution` (donut chart)
- **Dashboard unifié** : `SecOps-Pipeline — SOC Overview Dashboard` (`/app/dashboards#/view/secops-soc-overview-dashboard`).

---

#### 3. Résultats de Validation Technique (Checkpoints)

| Critère de validation | Commande / Cible | Résultat Obtenu | Statut |
| :--- | :--- | :--- | :---: |
| **Index `wazuh-alerts-*`** | `GET /_cat/indices/wazuh-alerts-*` | `green open` — **423** alertes indexées | **VALIDÉ** |
| **Index `app-logs-*`** | `python monitoring/elk/ship-app-logs.py` | **126** logs K8s indexés (`errors=0`) | **VALIDÉ** |
| **Objets sauvegardés & NDJSON** | `build-dashboards.ps1` | 10 objets importés (`success=True`), export NDJSON vérifié (11 lignes) | **VALIDÉ** |
| **Agrégations des 3 panneaux requis** | `verify-elk-dashboards.ps1` | Niveaux 3/4/5/7/10/12, Top règles & IP `203.0.113.42` (`18` échecs) | **VALIDÉ** |
| **Latence événement -> index** | Sonde `ELK_PROBE_*` dans `verify-elk-dashboards.ps1` | Visible dans `wazuh-alerts-*` en **6.75 s** | **VALIDÉ** |

---

#### 4. Prochaine Étape
- **Phase 8 — Gestion d'Incidents avec TheHive** (Issue **#12**) : Déploiement de TheHive, création du template de cas `wazuh-alert`, procédure manuelle SOC (`docs/ir-procedure.md`) et cycle complet d'un incident de `New` à `Closed`.


---

### Phase 8 — Gestion d'Incidents avec TheHive (27/12/2026)

#### 1. Objectif de la Phase
Déployer **TheHive 4** (`4.1.24-1`) sur `devsecops-net` pour gérer le cycle de vie des incidents SOC, configurer l'organisation `SecOps-SOC`, un compte analyste avec clé API, un template de cas `wazuh-alert` (4 tâches standard), documenter la procédure manuelle (`docs/ir-procedure.md`), et dérouler un cas complet de bout en bout à partir d'une vraie alerte Wazuh de Phase 6.

---

#### 2. Actions Réalisées en Détail

##### A. Branche Git & Déploiement TheHive 4 (`ir/thehive/`)
- Création de la branche `feat/phase-8-thehive-ir` liée à l'Issue GitHub **#12**.
- **`ir/thehive/docker-compose.yml`** : TheHive `4.1.24-1` (open source, sans licence) sur `devsecops-net`, exposé sur `127.0.0.1:9001` (évite le conflit avec SonarQube sur `9000`), stockage embarqué **BerkeleyJE + Lucene** (~666 MiB RAM, fonctionne simultanément avec Wazuh et `kind`) + service d'initialisation `thehive-init` réglant les permissions `uid=1000`.
- **`ir/thehive/application.conf.example`** : Modèle sans secret (le fichier `application.conf` et `.env` sont générés localement et ignorés par Git).

##### B. Bootstrap, Template & Procédure SOC
- **`ir/thehive/setup-thehive.ps1`** : Rotation du mot de passe `admin@thehive.local` par défaut, création de l'organisation `SecOps-SOC` et du compte `analyst@secops.local` (`org-admin`), génération de `THEHIVE_API_KEY` dans `ir/thehive/.env` (ignoré par Git), et import du template **`wazuh-alert`**.
- **`ir/thehive/case-templates/wazuh-alert.json`** : Template comportant 4 tâches ordonnées (`Triage`, `Containment`, `Eradication`, `Lessons Learned`), TLP/PAP AMBER (`2`), et tags par défaut.
- **`docs/ir-procedure.md`** : Runbook SOC complet définissant les rôles, le mapping de sévérité (Spec Section 5.4 : `<7` logué, `7–11` revue manuelle Medium, `>=12` High), l'extraction d'observables et les critères de clôture.

##### C. Parcours Complet d'un Cas d'Incident (`ir/thehive/walkthrough-test-case.ps1`)
- Récupération d'une vraie alerte Phase 6 (**ID `1798104536.735264`**, **Règle `100120`**, Niveau `12` — violation FIM sur `/etc/secops-app/config.py`).
- Création du **Cas #2** (`id=~37032`) depuis le template `wazuh-alert`.
- Attachement de **4 observables** (`rule ID`, `alert ID`, `agent/host`, `filename`).
- Exécution des **4 tâches** (`Waiting` -> `InProgress` -> `Completed`) avec journaux de résolution.
- Clôture du cas : **`status=Resolved`**, **`resolutionStatus=TruePositive`**.

---

#### 3. Résultats de Validation Technique (Checkpoints)

| Critère de validation | Commande / Cible | Résultat Obtenu | Statut |
| :--- | :--- | :--- | :---: |
| **Santé TheHive 4** | `GET http://127.0.0.1:9001/api/status` | `HTTP 200` — v`4.1.24-1`, schéma `99/99` (`error: null`) | **VALIDÉ** |
| **Organisation & API Key** | `setup-thehive.ps1` | `SecOps-SOC` + `analyst@secops.local` + `THEHIVE_API_KEY` | **VALIDÉ** |
| **Template `wazuh-alert`** | `case-templates/wazuh-alert.json` | Importé avec 4 tâches standard | **VALIDÉ** |
| **Cas de bout en bout** | `walkthrough-test-case.ps1` | **Cas #2** : 4 observables, 4 tâches `Completed`, `Resolved`/`TruePositive` | **VALIDÉ** |
| **Isolation des secrets** | `git check-ignore -v` | `ir/thehive/.env` et `ir/thehive/application.conf` ignorés | **VALIDÉ** |

---

#### 4. Prochaine Étape
- **Phase 9 — Automatisation Alert-to-Case** (Issue **#13**) : Connecteur Python (`ir/thehive/connector/`) interrogeant `wazuh-alerts-*` (règles niveau `>= 12`), déduplication par ID d'alerte et création automatique de cas enrichis dans TheHive.


---

### Phase 9 — Automatisation Alert-to-Case (28/12/2026)

#### 1. Objectif de la Phase
Mettre en place un connecteur automatisé entre l'indexer Wazuh/ELK (`wazuh-alerts-*`) et **TheHive 4** afin de promouvoir automatiquement les alertes critiques (niveau `>= 12` ou règles critiques `100102`, `100103`, `100111`, `100120`) en cas d'incident enrichis d'observables, avec déduplication stricte.

---

#### 2. Actions Réalisées en Détail

##### A. Branche Git & Connecteur (`ir/thehive/connector/`)
- Création de la branche `feat/phase-9-alert-to-case-automation` liée à l'Issue GitHub **#13**.
- **`ir/thehive/connector/alert_to_case.py`** :
  - Interroge `wazuh-alerts-*` via l'API REST sur `https://127.0.0.1:9200` (`--once`, `--daemon --interval 15`, `--seed-existing`).
  - Mappe automatiquement la sévérité (`level >= 12` -> High `3`, `7–11` -> Medium `2`, `< 7` -> Low `1`), applique le template `wazuh-alert` (4 tâches), et attache les observables (`ip` IOC, `username`, `host`, `wazuh-rule`, `wazuh-alert-id`, `filename`).
  - Déduplication à double niveau : fichier d'état local `ir/thehive/connector/state.json` (ignoré par Git) + vérification côté serveur TheHive via le tag `alert-<id>`.
- **`ir/thehive/connector/run-connector.ps1`** & **`ir/thehive/connector/verify-automation.ps1`** : Wrappers d'exécution et harnais de validation bout-en-bout.
- **`ir/thehive/connector/requirements.txt`** : Dépendances documentées (le script fonctionne également avec la stdlib Python 3.10+).

---

#### 3. Résultats de Validation Technique (Checkpoints)

| Critère de validation | Commande / Test | Résultat Obtenu | Statut |
| :--- | :--- | :--- | :---: |
| **Amorçage déduplication** | `alert_to_case.py --seed-existing` | `9` alertes historiques marquées dans `state.json` | **VALIDÉ** |
| **Création auto sur attaque** | `simulate-attacks.ps1` + `alert_to_case.py --once` | **5 cas créés automatiquement** (**Cas #3 à #7**, règles `100102`, `100111`, `100120`, 4–5 observables chacun) | **VALIDÉ** |
| **Déduplication au re-scan** | Second `alert_to_case.py --once` | **`created=0, skipped_dedup=14`** (0 doublon) | **VALIDÉ** |
| **Isolation d'état & secrets** | `git check-ignore -v ir/thehive/connector/state.json` | Ignoré par Git | **VALIDÉ** |

---

#### 4. Prochaine Étape
- **Phase 10 — Démonstration de Bout en Bout et Rapport Final** (Issue **#14**) : Répétition complète Shift-Left + Shift-Right, finalisation du README, métriques de validation et tag de release `v1.0`.
