<#
.SYNOPSIS
    Bootstraps TheHive 4 local configuration, secrets, org, analyst account,
    API key, and the 'wazuh-alert' case template.
.DESCRIPTION
    Two-step idempotent usage:
      1. -InitConfigOnly : writes gitignored ir/thehive/.env and ir/thehive/application.conf
      2. (no switch)     : waits for TheHive UP, rotates default admin password,
                           creates 'SecOps-SOC' org + 'analyst@secops.local' account,
                           generates THEHIVE_API_KEY, and imports 'wazuh-alert' template.
#>

[CmdletBinding()]
param (
    [switch]$InitConfigOnly = $false,
    [string]$BaseDir = "ir/thehive",
    [string]$TheHiveUrl = "http://127.0.0.1:9001",
    [string]$OrgName = "SecOps-SOC",
    [string]$AnalystLogin = "analyst@secops.local",
    [string]$TemplateFile = "ir/thehive/case-templates/wazuh-alert.json"
)

$ErrorActionPreference = "Stop"

function New-RandomSecret {
    param ([int]$Length = 24)
    $upper = "ABCDEFGHJKLMNPQRSTUVWXYZ"
    $lower = "abcdefghijkmnopqrstuvwxyz"
    $digit = "23456789"
    $all = $upper + $lower + $digit
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    $buf = New-Object byte[] ($Length + 4)
    $rng.GetBytes($buf)
    $chars = @(
        $upper[$buf[0] % $upper.Length],
        $lower[$buf[1] % $lower.Length],
        $digit[$buf[2] % $digit.Length]
    )
    for ($i = 3; $i -lt $Length; $i++) {
        $chars += $all[$buf[$i] % $all.Length]
    }
    return -join $chars
}

$envFile = Join-Path $BaseDir ".env"
$confFile = Join-Path $BaseDir "application.conf"

# 1. Generate or read .env
if (-not (Test-Path $envFile)) {
    $playKey = New-RandomSecret -Length 48
    $adminPass = New-RandomSecret -Length 20
    $analystPass = New-RandomSecret -Length 20
    $envContent = @"
THEHIVE_PLAY_SECRET=$playKey
THEHIVE_ADMIN_PASSWORD=$adminPass
THEHIVE_ORG=$OrgName
THEHIVE_ANALYST_LOGIN=$AnalystLogin
THEHIVE_ANALYST_PASSWORD=$analystPass
"@
    Set-Content -Path $envFile -Value $envContent -Encoding ASCII
    Write-Host "[OK] Generated local secrets in '$envFile' (gitignored)." -ForegroundColor Green
} else {
    Write-Host "[OK] Reusing existing '$envFile' (gitignored)." -ForegroundColor Yellow
}

$kv = @{}
Get-Content $envFile | ForEach-Object {
    if ($_ -match "^([A-Z0-9_]+)=(.*)$") { $kv[$matches[1]] = $matches[2].Trim() }
}

# 2. Generate application.conf
if (-not (Test-Path $confFile)) {
    $template = Get-Content (Join-Path $BaseDir "application.conf.example") -Raw
    $rendered = $template.Replace("<generated-at-setup-time>", $kv["THEHIVE_PLAY_SECRET"])
    Set-Content -Path $confFile -Value $rendered -Encoding ASCII
    Write-Host "[OK] Generated '$confFile' (gitignored)." -ForegroundColor Green
} else {
    Write-Host "[OK] Reusing existing '$confFile' (gitignored)." -ForegroundColor Yellow
}

if ($InitConfigOnly) {
    Write-Host "[SUCCESS] Config initialized. Start TheHive with: docker compose -f ir/thehive/docker-compose.yml up -d" -ForegroundColor Green
    exit 0
}

# 3. Bootstrap TheHive via REST API using Python stdlib
$pySetup = @'
import http.cookiejar
import json
import sys
import urllib.error
import urllib.request

base_url = sys.argv[1].rstrip("/")
env_file = sys.argv[2]
org_name = sys.argv[3]
analyst_login = sys.argv[4]
template_file = sys.argv[5]

kv = {}
with open(env_file, "r", encoding="utf-8") as fh:
    for line in fh:
        line = line.strip()
        if "=" in line and not line.startswith("#"):
            k, v = line.split("=", 1)
            kv[k.strip()] = v.strip()

admin_pass = kv["THEHIVE_ADMIN_PASSWORD"]
analyst_pass = kv["THEHIVE_ANALYST_PASSWORD"]

cj = http.cookiejar.CookieJar()
opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(cj))

def req(path, method="GET", body=None, api_key=None):
    headers = {"Content-Type": "application/json"}
    if api_key:
        headers["Authorization"] = f"Bearer {api_key}"
    data = json.dumps(body).encode("utf-8") if body is not None else None
    r = urllib.request.Request(f"{base_url}{path}", data=data, method=method, headers=headers)
    try:
        with (urllib.request.urlopen(r, timeout=20) if api_key else opener.open(r, timeout=20)) as resp:
            raw = resp.read().decode("utf-8")
            if not raw.strip():
                return resp.status, None
            try:
                return resp.status, json.loads(raw)
            except ValueError:
                return resp.status, raw.strip()
    except urllib.error.HTTPError as e:
        raw = e.read().decode("utf-8", errors="replace")
        return e.code, raw

# Authenticate as admin via /api/login session cookie (default 'secret' or already rotated)
st, me = req("/api/login", method="POST", body={"user": "admin@thehive.local", "password": admin_pass})
if st != 200:
    st, me = req("/api/login", method="POST", body={"user": "admin@thehive.local", "password": "secret"})
    if st != 200:
        raise RuntimeError(f"Cannot authenticate to TheHive as admin@thehive.local: HTTP {st} {me}")
    st2, res2 = req(f"/api/v1/user/{me['_id']}/password/set", method="POST", body={"password": admin_pass})
    if st2 not in (200, 204):
        raise RuntimeError(f"Failed to rotate admin password: HTTP {st2} {res2}")
    print("[OK] Rotated default admin@thehive.local password.")
else:
    print("[OK] Authenticated with rotated admin@thehive.local password.")

# Ensure org exists
st, orgs = req("/api/v1/organisation")
existing_org = [o for o in (orgs or []) if o.get("name") == org_name] if isinstance(orgs, list) else []
if not existing_org:
    st, org_res = req("/api/v1/organisation", method="POST", body={"name": org_name, "description": "SecOps-Pipeline Blue Team SOC"})
    if st not in (200, 201):
        raise RuntimeError(f"Failed to create org '{org_name}': HTTP {st} {org_res}")
    print(f"[OK] Created organisation '{org_name}'.")
else:
    print(f"[OK] Organisation '{org_name}' already exists.")

# Ensure analyst account exists inside the org
st, users = req("/api/v1/user")
existing_user = [u for u in (users or []) if u.get("login") == analyst_login] if isinstance(users, list) else []
if not existing_user:
    st, u_res = req(
        "/api/v1/user",
        method="POST",
        body={
            "login": analyst_login,
            "name": "SOC Analyst",
            "organisation": org_name,
            "profile": "org-admin",
            "password": analyst_pass,
        },
    )
    if st not in (200, 201):
        raise RuntimeError(f"Failed to create analyst '{analyst_login}': HTTP {st} {u_res}")
    analyst_id = u_res["_id"]
    print(f"[OK] Created analyst account '{analyst_login}' in '{org_name}'.")
else:
    analyst_id = existing_user[0]["_id"]
    print(f"[OK] Analyst account '{analyst_login}' already exists.")

# Ensure API key exists for analyst
api_key = kv.get("THEHIVE_API_KEY", "")
if api_key:
    st, chk = req("/api/v1/user/current", api_key=api_key)
    if st != 200:
        api_key = ""
if not api_key:
    st, key_res = req(f"/api/v1/user/{analyst_id}/key/renew", method="POST", body={})
    if st not in (200, 201) or not key_res:
        raise RuntimeError(f"Failed to generate analyst API key: HTTP {st} {key_res}")
    api_key = key_res.strip('"') if isinstance(key_res, str) else key_res.get("key", "")
    lines = []
    found = False
    with open(env_file, "r", encoding="utf-8") as fh:
        for line in fh:
            if line.startswith("THEHIVE_API_KEY="):
                lines.append(f"THEHIVE_API_KEY={api_key}\n")
                found = True
            else:
                lines.append(line if line.endswith("\n") else line + "\n")
    if not found:
        lines.append(f"THEHIVE_API_KEY={api_key}\n")
    with open(env_file, "w", encoding="utf-8") as fh:
        fh.writelines(lines)
    print(f"[OK] Generated API key for '{analyst_login}' and saved to '{env_file}' (gitignored).")
else:
    print(f"[OK] Existing valid THEHIVE_API_KEY found in '{env_file}'.")

# Import Case Template 'wazuh-alert' as analyst inside SecOps-SOC org
with open(template_file, "r", encoding="utf-8") as fh:
    tpl = json.load(fh)

st, tpl_check = req("/api/v1/query", method="POST", body={"query": [{"_name": "listCaseTemplate"}]}, api_key=api_key)
existing_tpl = [t for t in (tpl_check or []) if t.get("name") == tpl["name"]] if isinstance(tpl_check, list) else []
if not existing_tpl:
    st, tpl_res = req("/api/case/template", method="POST", body=tpl, api_key=api_key)
    if st not in (200, 201):
        raise RuntimeError(f"Failed to import case template '{tpl['name']}': HTTP {st} {tpl_res}")
    print(f"[OK] Imported case template '{tpl['name']}' with {len(tpl['tasks'])} task(s).")
else:
    print(f"[OK] Case template '{tpl['name']}' already exists.")

print("[SUCCESS] TheHive 4 bootstrap complete!")
print(f"Dashboard URL : {base_url}")
print(f"Organisation  : {org_name}")
print(f"Analyst login : {analyst_login} (password & API key in {env_file})")
'@

$pySetup | & python - $TheHiveUrl $envFile $OrgName $AnalystLogin $TemplateFile
if ($LASTEXITCODE -ne 0) {
    throw "TheHive bootstrap failed."
}
