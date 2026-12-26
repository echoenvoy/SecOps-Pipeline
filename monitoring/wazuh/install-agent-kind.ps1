<#
.SYNOPSIS
    Installs and enrolls a Wazuh Agent (v4.9.0) inside the kind Kubernetes node
    (devsecops-lab-control-plane), configures real-time FIM on sensitive paths
    and Kubernetes pod log ingestion for the target app.
#>

[CmdletBinding()]
param (
    [string]$KindNode = "devsecops-lab-control-plane",
    [string]$WazuhManager = "wazuh.manager",
    [string]$AgentName = "kind-devsecops-node",
    [string]$AgentVersion = "4.9.0-1",
    [string]$AppConfigSrc = "app/config.py"
)

$ErrorActionPreference = "Stop"

Write-Host "================================================================================" -ForegroundColor Cyan
Write-Host ">>> [WAZUH AGENT] Installing & Enrolling Agent on '$KindNode'" -ForegroundColor Cyan
Write-Host "================================================================================" -ForegroundColor Cyan

# 1. Seed monitored target-app config directory on the kind node (mirrors /app/config.py for FIM)
& docker exec $KindNode mkdir -p /etc/secops-app
Get-Content $AppConfigSrc -Raw | & docker exec -i $KindNode sh -c "cat > /etc/secops-app/config.py"
Write-Host "[OK] Seeded /etc/secops-app/config.py on '$KindNode' for FIM monitoring." -ForegroundColor Green

# 2. Install wazuh-agent package if missing (or finish configuring if unpacked)
$hasConfigured = & docker exec $KindNode sh -c "dpkg -s wazuh-agent 2>/dev/null | grep -q 'Status: install ok installed' && echo YES || echo NO"
if ($hasConfigured.Trim() -ne "YES") {
    $debUrl = "https://packages.wazuh.com/4.x/apt/pool/main/w/wazuh-agent/wazuh-agent_${AgentVersion}_amd64.deb"
    Write-Host "Downloading and installing wazuh-agent ${AgentVersion}..." -ForegroundColor DarkGray
    $installCmd = "export DEBIAN_FRONTEND=noninteractive && apt-get update -qq && apt-get install -y -qq curl procps lsb-release >/dev/null && (test -f /var/ossec/bin/wazuh-control && dpkg --configure -a || (curl -fsSL -o /tmp/wazuh-agent.deb $debUrl && WAZUH_MANAGER='$WazuhManager' WAZUH_AGENT_NAME='$AgentName' dpkg -i /tmp/wazuh-agent.deb && rm -f /tmp/wazuh-agent.deb))"
    & docker exec $KindNode sh -c $installCmd
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to install wazuh-agent on $KindNode"
    }
    Write-Host "[OK] Installed wazuh-agent ${AgentVersion}." -ForegroundColor Green
} else {
    Write-Host "[OK] wazuh-agent already installed on '$KindNode'." -ForegroundColor Yellow
}

# 3. Configure agent ossec.conf: manager address, real-time FIM on /etc & /etc/secops-app, K8s pod logs
$agentConf = @"
<ossec_config>
  <client>
    <server>
      <address>$WazuhManager</address>
      <port>1514</port>
      <protocol>tcp</protocol>
    </server>
    <config-profile>debian, debian13</config-profile>
    <notify_time>10</notify_time>
    <time-reconnect>60</time-reconnect>
    <auto_restart>yes</auto_restart>
    <crypto_method>aes</crypto_method>
    <enrollment>
      <enabled>yes</enabled>
      <manager_address>$WazuhManager</manager_address>
      <port>1515</port>
      <agent_name>$AgentName</agent_name>
    </enrollment>
  </client>

  <syscheck>
    <disabled>no</disabled>
    <frequency>60</frequency>
    <scan_on_start>yes</scan_on_start>
    <alert_new_files>yes</alert_new_files>
    <auto_ignore frequency="10" timeframe="3600">no</auto_ignore>
    <directories check_all="yes" realtime="yes" report_changes="yes">/etc/secops-app</directories>
    <directories check_all="yes" realtime="yes">/etc/kubernetes/manifests</directories>
    <directories>/etc</directories>
    <ignore>/etc/mtab</ignore>
    <ignore>/etc/hosts.deny</ignore>
    <ignore>/etc/adjtime</ignore>
    <ignore type="sregex">.log$|.swp$</ignore>
    <skip_nfs>yes</skip_nfs>
    <skip_dev>yes</skip_dev>
    <skip_proc>yes</skip_proc>
    <skip_sys>yes</skip_sys>
  </syscheck>

  <wodle name="syscollector">
    <disabled>no</disabled>
    <interval>1h</interval>
    <scan_on_start>yes</scan_on_start>
    <hardware>yes</hardware>
    <os>yes</os>
    <network>yes</network>
    <packages>yes</packages>
    <ports all="no">yes</ports>
    <processes>yes</processes>
  </wodle>

  <!-- Ingest live Kubernetes pod logs for target-app -->
  <localfile>
    <log_format>syslog</log_format>
    <location>/var/log/pods/devsecops-app_target-app-*/target-app/*.log</location>
  </localfile>

  <!-- Local container/host audit log for simulated app attacks -->
  <localfile>
    <log_format>syslog</log_format>
    <location>/var/log/secops-target-app.log</location>
  </localfile>

  <logging>
    <log_format>plain</log_format>
  </logging>
</ossec_config>
"@

# Ensure local log file exists before starting agent
& docker exec $KindNode sh -c "touch /var/log/secops-target-app.log"
$agentConf | & docker exec -i $KindNode sh -c "cat > /var/ossec/etc/ossec.conf"
& docker exec $KindNode sh -c "chown root:wazuh /var/ossec/etc/ossec.conf && chmod 640 /var/ossec/etc/ossec.conf"

# 4. Enable and restart wazuh-agent via systemd
& docker exec $KindNode sh -c "systemctl daemon-reload && systemctl enable wazuh-agent >/dev/null 2>&1 && systemctl restart wazuh-agent"
if ($LASTEXITCODE -ne 0) {
    throw "Failed to start wazuh-agent service on $KindNode"
}

Write-Host "Waiting for agent to connect and report Active on '$WazuhManager'..." -ForegroundColor DarkGray
$active = $false
for ($i = 0; $i -lt 24; $i++) {
    Start-Sleep -Seconds 5
    $agentsOut = & docker exec wazuh.manager /var/ossec/bin/agent_control -l 2>$null
    if ($agentsOut -match "$AgentName.*Active") {
        $active = $true
        break
    }
}

Write-Host ""
& docker exec wazuh.manager /var/ossec/bin/agent_control -l
if (-not $active) {
    Write-Host "[WARNING] Agent did not reach Active yet. Check logs on '$KindNode':" -ForegroundColor Yellow
    & docker exec $KindNode tail -n 25 /var/ossec/logs/ossec.log
    exit 1
}

Write-Host ""
Write-Host "[SUCCESS] Wazuh agent '$AgentName' is Active and enrolled with '$WazuhManager'!" -ForegroundColor Green
