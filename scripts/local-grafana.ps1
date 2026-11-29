param(
    [ValidateSet('start', 'stop', 'status')]
    [string]$Action = 'start'
)

$ErrorActionPreference = 'Stop'
$repositoryRoot = Split-Path -Parent $PSScriptRoot
$toolRoot = Join-Path $repositoryRoot '.tools'
$grafanaVersion = '13.3.2'
$grafanaHome = Join-Path $toolRoot "grafana-$grafanaVersion"
$grafanaExecutable = Join-Path $grafanaHome 'bin\grafana.exe'
$grafanaArchive = Join-Path $toolRoot "grafana_${grafanaVersion}_44555861735_windows_amd64.tar.gz"
$grafanaArchiveTemporary = "$grafanaArchive.download"
$grafanaArchiveSha256 = '8545e8702b219220dddf687053ddfc0503f3acd5bb80a4a401daa2d5faae1056'
$grafanaExecutableSha256 = '9ea6260ee35b5f9bfeec30333e97c784e85c5caaf93e59e6061b308db70071f8'
$pluginId = 'grafana-amazonprometheus-datasource'
$pluginVersion = '3.3.5'
$localRoot = Join-Path $env:LOCALAPPDATA 'CreditIntelligence\Grafana'
$pluginDirectory = Join-Path $localRoot 'plugins'
$pluginInstallDirectory = Join-Path $pluginDirectory $pluginId
$provisioningSource = Join-Path $repositoryRoot 'observability\local-grafana\provisioning'
$provisioningDirectory = Join-Path $localRoot 'provisioning'
$dashboardDirectory = Join-Path $localRoot 'dashboards'
$grafanaDataDirectory = Join-Path $localRoot 'data-readonly'
$awsConfigPath = Join-Path $localRoot 'aws-config'
$pidPath = Join-Path $localRoot 'grafana.pid'
$workspaceId = 'ws-4041df63-74c3-4c74-aa65-4273d02beca7'
$region = 'us-east-2'
$profile = 'credit-demo'
$expectedAccount = '526808519005'
$port = 3000
$healthUrl = "http://127.0.0.1:$port/api/health"

function Get-RunningGrafanaProcess {
    if (-not (Test-Path -LiteralPath $pidPath)) {
        return $null
    }

    $savedPid = 0
    $pidRecord = (Get-Content -LiteralPath $pidPath -Raw).Trim().Split('|')
    if (-not [int]::TryParse($pidRecord[0], [ref]$savedPid)) {
        throw "Invalid local Grafana PID file: $pidPath"
    }

    $process = Get-Process -Id $savedPid -ErrorAction SilentlyContinue
    if ($null -eq $process) {
        return $null
    }

    $processPath = $process.Path
    if (-not $processPath -or [IO.Path]::GetFullPath($processPath) -ne [IO.Path]::GetFullPath($grafanaExecutable)) {
        throw "PID $savedPid is not the local Grafana process; leaving it untouched."
    }

    return $process
}

function Test-LocalGrafanaListener {
    param([int]$ProcessId)

    $listeners = @(Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue)
    $ownedIpv4Loopback = @($listeners | Where-Object { $_.OwningProcess -eq $ProcessId -and $_.LocalAddress -eq '127.0.0.1' })
    $nonLoopback = @($listeners | Where-Object { $_.LocalAddress -notin @('127.0.0.1', '::1') })
    return ($ownedIpv4Loopback.Count -gt 0 -and $nonLoopback.Count -eq 0)
}

function Get-AmpJobHealth {
    $checks = @(
        [pscustomobject]@{ Job = 'credit-core'; Query = 'count(http_server_requests_seconds_count{job="credit-core"})' },
        [pscustomobject]@{ Job = 'intelligence-worker'; Query = 'count(intelligence_worker_messages_total{job="intelligence-worker"})' }
    )
    $healthyJobs = @()
    $unknownJobs = @()
    foreach ($check in $checks) {
        try {
            $encodedQuery = [uri]::EscapeDataString($check.Query)
            $result = Invoke-RestMethod -Uri "http://127.0.0.1:$port/api/datasources/proxy/uid/amp-poc/api/v1/query?query=$encodedQuery" -TimeoutSec 30
        } catch {
            if ($check.Job -eq 'credit-core') { throw }
            $unknownJobs += $check.Job
            continue
        }
        if ($result.status -ne 'success' -and $check.Job -ne 'credit-core') {
            $unknownJobs += $check.Job
            continue
        }
        $sample = @($result.data.result | Select-Object -First 1)
        if ($result.status -eq 'success' -and $sample.Count -gt 0 -and [double]$sample[0].value[1] -gt 0) {
            $healthyJobs += $check.Job
        }
    }
    $missingJobs = @($checks | Where-Object { $healthyJobs -notcontains $_.Job } | ForEach-Object { $_.Job })
    $missingJobs = @($missingJobs | Where-Object { $unknownJobs -notcontains $_ })
    return [pscustomobject]@{ Jobs = $healthyJobs; MissingJobs = $missingJobs; UnknownJobs = $unknownJobs; Healthy = ($healthyJobs -contains 'credit-core') }
}

function Test-HardenedProcessMarker {
    param([System.Diagnostics.Process]$Process)

    if (-not (Test-Path -LiteralPath $pidPath)) { return $false }
    $parts = (Get-Content -LiteralPath $pidPath -Raw).Trim().Split('|')
    if ($parts.Count -ne 2 -or $parts[0] -ne [string]$Process.Id) { return $false }
    $startTicks = 0L
    if (-not [long]::TryParse($parts[1], [ref]$startTicks)) { return $false }
    return ($Process.StartTime.ToUniversalTime().Ticks -eq $startTicks)
}

function Stop-LocalGrafana {
    $process = Get-RunningGrafanaProcess
    if ($null -eq $process) {
        Remove-Item -LiteralPath $pidPath -Force -ErrorAction SilentlyContinue
        Write-Output 'Grafana local is not running.'
        return
    }

    if (-not (Test-HardenedProcessMarker -Process $process)) {
        throw 'Grafana does not have a matching process-start marker; it was left untouched.'
    }
    Stop-Process -Id $process.Id
    Remove-Item -LiteralPath $pidPath -Force
    Write-Output 'Grafana local stopped.'
}

function Stop-OwnedGrafanaProcess {
    param([System.Diagnostics.Process]$Process)

    if ($null -ne $Process -and -not $Process.HasExited) {
        $Process.Kill()
        $Process.WaitForExit(5000) | Out-Null
    }
    if ($null -ne $Process -and (Test-HardenedProcessMarker -Process $Process)) {
        Remove-Item -LiteralPath $pidPath -Force -ErrorAction SilentlyContinue
    }
}

function Invoke-AwsCli {
    param([string[]]$Arguments)

    $previousConfigFile = [Environment]::GetEnvironmentVariable('AWS_CONFIG_FILE', 'Process')
    $previousCredentialsFile = [Environment]::GetEnvironmentVariable('AWS_SHARED_CREDENTIALS_FILE', 'Process')
    try {
        $env:AWS_CONFIG_FILE = $script:awsConfigSource
        $env:AWS_SHARED_CREDENTIALS_FILE = $script:awsCredentialsSource
        & $script:awsExecutable @Arguments
        if ($LASTEXITCODE -ne 0) {
            throw "AWS CLI failed (exit $LASTEXITCODE): $($Arguments[0])"
        }
    } finally {
        [Environment]::SetEnvironmentVariable('AWS_CONFIG_FILE', $previousConfigFile, 'Process')
        [Environment]::SetEnvironmentVariable('AWS_SHARED_CREDENTIALS_FILE', $previousCredentialsFile, 'Process')
    }
}

if ($Action -eq 'status') {
    $process = Get-RunningGrafanaProcess
    if ($null -eq $process) {
        Write-Output 'Grafana local is not running.'
        exit 1
    }
    try {
        $health = Invoke-RestMethod -Uri $healthUrl -TimeoutSec 5
        $dashboard = Invoke-RestMethod -Uri "http://127.0.0.1:$port/api/search?query=Credit%20Intelligence%20PoC" -TimeoutSec 5 | Where-Object { $_.uid -eq 'credit-intelligence-poc' } | Select-Object -First 1
        if ($health.database -ne 'ok' -or $null -eq $dashboard) {
            throw 'Grafana is healthy but the provisioned dashboard is missing.'
        }
        if (-not (Test-HardenedProcessMarker -Process $process)) {
            throw 'Grafana process is missing the hardened configuration marker; stop it and run start again.'
        }
        if (-not (Test-LocalGrafanaListener -ProcessId $process.Id)) { throw 'Grafana listener is not owned by this process or is not restricted to loopback.' }
        $ampHealth = Get-AmpJobHealth
        if (-not $ampHealth.Healthy) {
            throw 'AMP is missing the Java request metric series needed to verify the datasource.'
        }
        $status = [pscustomobject]@{ ProcessId = $process.Id; Version = $health.version; Url = "http://127.0.0.1:$port$($dashboard.url)"; AmpJobs = ($ampHealth.Jobs -join ', '); MissingAmpJobs = ($ampHealth.MissingJobs -join ', '); UnknownAmpJobs = ($ampHealth.UnknownJobs -join ', ') }
        Write-Output $status
        return
    } catch {
        Write-Error "Grafana status check failed: $($_.Exception.Message)"
        exit 1
    }
}

$startupMutex = New-Object Threading.Mutex($false, 'Local\CreditIntelligenceGrafanaStart')
$mutexAcquired = $false
try {
    try {
        $mutexAcquired = $startupMutex.WaitOne(0)
    } catch [Threading.AbandonedMutexException] {
        $mutexAcquired = $true
    }
    if (-not $mutexAcquired) { throw 'Another local Grafana start or stop operation is already in progress.' }

    if ($Action -eq 'stop') {
        Stop-LocalGrafana
        return
    }

if (-not (Test-Path -LiteralPath $grafanaExecutable)) {
    New-Item -ItemType Directory -Path $toolRoot -Force | Out-Null
    if (-not (Test-Path -LiteralPath $grafanaArchive)) {
        Remove-Item -LiteralPath $grafanaArchiveTemporary -Force -ErrorAction SilentlyContinue
        Invoke-WebRequest -UseBasicParsing -Uri 'https://dl.grafana.com/grafana/release/13.3.2/grafana_13.3.2_44555861735_windows_amd64.tar.gz' -OutFile $grafanaArchiveTemporary
        $downloadHash = (Get-FileHash -LiteralPath $grafanaArchiveTemporary -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($downloadHash -ne $grafanaArchiveSha256) {
            Remove-Item -LiteralPath $grafanaArchiveTemporary -Force
            throw 'Grafana download SHA-256 mismatch; the incomplete download was removed.'
        }
        Move-Item -LiteralPath $grafanaArchiveTemporary -Destination $grafanaArchive -Force
    }
    $archiveHash = (Get-FileHash -LiteralPath $grafanaArchive -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($archiveHash -ne $grafanaArchiveSha256) {
        Remove-Item -LiteralPath $grafanaArchive -Force
        throw "Grafana archive SHA-256 mismatch; refusing to extract $grafanaArchive."
    }
    $tarExecutable = Get-Command tar -ErrorAction SilentlyContinue
    if ($null -eq $tarExecutable) {
        throw 'Windows tar.exe was not found; Grafana archive is verified but cannot be extracted.'
    }
    & $tarExecutable.Source -xzf $grafanaArchive -C $toolRoot
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $grafanaExecutable)) {
        throw 'Grafana archive extraction failed or did not create bin\grafana.exe.'
    }
}
$cachedExecutableHash = (Get-FileHash -LiteralPath $grafanaExecutable -Algorithm SHA256).Hash.ToLowerInvariant()
if ($cachedExecutableHash -ne $grafanaExecutableSha256) {
    throw 'Cached Grafana executable failed the pinned SHA-256 check; replace the local .tools\grafana-13.3.2 directory before retrying.'
}

$awsCommand = Get-Command aws -ErrorAction SilentlyContinue
if ($null -eq $awsCommand) {
    throw 'AWS CLI was not found in PATH.'
}
$script:awsExecutable = $awsCommand.Source
$configSource = if ($env:AWS_CONFIG_FILE) { $env:AWS_CONFIG_FILE } else { Join-Path $env:USERPROFILE '.aws\config' }
if (-not (Test-Path -LiteralPath $configSource)) {
    throw "AWS config file was not found: $configSource"
}
$script:awsConfigSource = [IO.Path]::GetFullPath((Resolve-Path -LiteralPath $configSource).Path)
$credentialsSource = if ($env:AWS_SHARED_CREDENTIALS_FILE) { $env:AWS_SHARED_CREDENTIALS_FILE } else { Join-Path $env:USERPROFILE '.aws\credentials' }
$script:awsCredentialsSource = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($credentialsSource)
if ([IO.Path]::GetFullPath($awsConfigPath) -ieq $script:awsConfigSource -or [IO.Path]::GetFullPath($awsConfigPath) -ieq $script:awsCredentialsSource) {
    throw 'AWS configuration or credentials input cannot point to the generated Grafana config file.'
}

New-Item -ItemType Directory -Path $localRoot -Force | Out-Null
New-Item -ItemType Directory -Path $pluginDirectory, $dashboardDirectory, $provisioningDirectory -Force | Out-Null

$account = (Invoke-AwsCli -Arguments @('sts', 'get-caller-identity', '--profile', $profile, '--region', $region, '--query', 'Account', '--output', 'text')).Trim()
if ($account -ne $expectedAccount) {
    throw "AWS profile '$profile' points to account $account; expected $expectedAccount."
}

$credentialCheck = Invoke-AwsCli -Arguments @('configure', 'export-credentials', '--profile', $profile, '--format', 'process') | ConvertFrom-Json
if (-not $credentialCheck.Expiration) {
    throw "AWS profile '$profile' did not return refreshable temporary credentials."
}
$credentialCheck = $null

$awsConfigText = [IO.File]::ReadAllText($script:awsConfigSource)
if ($awsConfigText -notmatch '(?m)^\[profile credit-demo\]') {
    throw "AWS profile '$profile' is not defined in $configSource."
}
$credentialHelper = Join-Path $PSScriptRoot 'export_grafana_credentials.ps1'
if ($credentialHelper -match '[^A-Za-z0-9_.:\\-]') {
    throw 'The credential helper path contains Windows shell metacharacters; move the repository to a simple path and retry.'
}
$processCommand = 'powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File {0}' -f $credentialHelper
$awsConfig = "[profile grafana-local]`r`nregion = $region`r`ncredential_process = $processCommand`r`n"
[IO.File]::WriteAllText($awsConfigPath, $awsConfig, (New-Object Text.UTF8Encoding($false)))

$workspaceEndpoint = (Invoke-AwsCli -Arguments @('amp', 'describe-workspace', '--workspace-id', $workspaceId, '--profile', $profile, '--region', $region, '--query', 'workspace.prometheusEndpoint', '--output', 'text')).Trim().TrimEnd('/')
if (-not $workspaceEndpoint.StartsWith("https://aps-workspaces.$region.amazonaws.com/workspaces/")) {
    throw 'AMP returned an unexpected workspace endpoint; refusing to provision the data source.'
}

Copy-Item -Path (Join-Path $provisioningSource '*') -Destination $provisioningDirectory -Recurse -Force
$dashboardSource = Join-Path $repositoryRoot 'docs\dashboards\credit-intelligence.json'
$dashboardOutput = Join-Path $dashboardDirectory 'credit-intelligence.json'
$pythonCommand = Get-Command py -ErrorAction SilentlyContinue
if ($null -ne $pythonCommand) {
    & $pythonCommand.Source -3 (Join-Path $PSScriptRoot 'prepare_local_grafana.py') $dashboardSource $dashboardOutput
} else {
    $pythonCommand = Get-Command python -ErrorAction SilentlyContinue
    if ($null -eq $pythonCommand) {
        throw 'Python 3 was not found; it is required to adapt the versioned dashboard for Grafana provisioning.'
    }
    & $pythonCommand.Source (Join-Path $PSScriptRoot 'prepare_local_grafana.py') $dashboardSource $dashboardOutput
}
if ($LASTEXITCODE -ne 0) {
    throw 'Failed to prepare the local dashboard JSON.'
}

$pluginManifest = Join-Path $pluginInstallDirectory 'plugin.json'
if (-not (Test-Path -LiteralPath $pluginManifest)) {
    $temporaryPluginDirectory = Join-Path $toolRoot ("plugin-stage-{0}" -f [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $temporaryPluginDirectory -Force | Out-Null
    try {
        $installInfo = New-Object Diagnostics.ProcessStartInfo
        $installInfo.FileName = $grafanaExecutable
        $installInfo.Arguments = "cli plugins install $pluginId $pluginVersion"
        $installInfo.WorkingDirectory = $grafanaHome
        $installInfo.UseShellExecute = $false
        $installInfo.RedirectStandardOutput = $true
        $installInfo.EnvironmentVariables.Clear()
        foreach ($name in @('SystemRoot', 'WINDIR', 'TEMP', 'TMP', 'USERPROFILE', 'APPDATA', 'LOCALAPPDATA')) {
            $value = [Environment]::GetEnvironmentVariable($name, 'Process')
            if ($value) { $installInfo.EnvironmentVariables[$name] = $value }
        }
        $installInfo.EnvironmentVariables['PATH'] = "$env:SystemRoot\System32;$env:SystemRoot\System32\WindowsPowerShell\v1.0;$env:SystemRoot"
        $installInfo.EnvironmentVariables['GF_PLUGIN_DIR'] = $temporaryPluginDirectory
        $installer = [Diagnostics.Process]::Start($installInfo)
        $installerOutput = $installer.StandardOutput.ReadToEnd()
        $installer.WaitForExit()
        [IO.File]::WriteAllText((Join-Path $localRoot 'plugin-install.log'), $installerOutput, (New-Object Text.UTF8Encoding($false)))
        if ($installer.ExitCode -ne 0) {
            throw "Grafana plugin installation failed; see $(Join-Path $localRoot 'plugin-install.log')."
        }

        $installedPluginPath = Join-Path $temporaryPluginDirectory $pluginId
        $stagedManifest = Join-Path $installedPluginPath 'plugin.json'
        if (-not (Test-Path -LiteralPath $stagedManifest)) { throw "Grafana plugin '$pluginId' was not found after installation." }
        $stagedVersion = (Get-Content -LiteralPath $stagedManifest -Raw | ConvertFrom-Json).info.version
        if ($stagedVersion -ne $pluginVersion) { throw "AMP plugin version $stagedVersion is installed; expected $pluginVersion." }

        $publishDirectory = "$pluginInstallDirectory.publish"
        Remove-Item -LiteralPath $publishDirectory -Recurse -Force -ErrorAction SilentlyContinue
        Copy-Item -LiteralPath $installedPluginPath -Destination $publishDirectory -Recurse -Force
        if (Test-Path -LiteralPath $pluginInstallDirectory) { Remove-Item -LiteralPath $pluginInstallDirectory -Recurse -Force }
        Move-Item -LiteralPath $publishDirectory -Destination $pluginInstallDirectory
    } finally {
        Remove-Item -LiteralPath $temporaryPluginDirectory -Recurse -Force -ErrorAction SilentlyContinue
    }
}
$installedVersion = (Get-Content -LiteralPath $pluginManifest -Raw | ConvertFrom-Json).info.version
if ($installedVersion -ne $pluginVersion) {
    throw "AMP plugin version $installedVersion is installed; expected $pluginVersion."
}

$startedByThisInvocation = $false
$process = Get-RunningGrafanaProcess
if ($null -ne $process) {
    if (-not (Test-HardenedProcessMarker -Process $process)) {
        throw 'An older Grafana process is running. Stop it first so the hardened local settings take effect.'
    }
    try {
        $existingHealth = Invoke-RestMethod -Uri $healthUrl -TimeoutSec 5
        if ($existingHealth.database -ne 'ok') { throw 'Existing Grafana database is not ready.' }
        if (-not (Test-LocalGrafanaListener -ProcessId $process.Id)) { throw 'Existing Grafana listener is not owned by this process or is not restricted to loopback.' }
    } catch {
        throw 'A previous local Grafana process is running but not healthy; use the stop action before restarting it.'
    }
} else {
    $listener = Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -ne $listener) {
        throw "Port $port is already used by another process; it was left untouched."
    }

    $dashboardEnv = $dashboardDirectory
    $environmentNames = @(
        'AWS_CONFIG_FILE', 'AWS_SHARED_CREDENTIALS_FILE', 'AWS_LOGIN_CACHE_DIRECTORY', 'AWS_PROFILE', 'AWS_REGION', 'AWS_SDK_LOAD_CONFIG', 'AWS_CA_BUNDLE',
        'AWS_ACCESS_KEY_ID', 'AWS_SECRET_ACCESS_KEY', 'AWS_SESSION_TOKEN',
        'HTTP_PROXY', 'HTTPS_PROXY', 'NO_PROXY',
        'CREDIT_GRAFANA_AWS_CLI', 'CREDIT_GRAFANA_AWS_CONFIG', 'CREDIT_GRAFANA_SHARED_CREDENTIALS',
        'GF_AUTH_SIGV4_AUTH_ENABLED', 'GF_AUTH_ANONYMOUS_ENABLED', 'GF_AUTH_ANONYMOUS_ORG_ROLE',
        'GF_AUTH_DISABLE_LOGIN_FORM', 'GF_AUTH_BASIC_ENABLED', 'GF_SECURITY_DISABLE_INITIAL_ADMIN_CREATION', 'GF_USERS_ALLOW_SIGN_UP', 'GF_SECURITY_ALLOW_EMBEDDING',
        'GF_SERVER_HTTP_ADDR', 'GF_SERVER_HTTP_PORT', 'GF_SERVER_ROOT_URL',
        'GF_SERVER_DOMAIN', 'GF_SERVER_ENFORCE_DOMAIN',
        'GF_PATHS_DATA', 'GF_PATHS_LOGS', 'GF_PATHS_PLUGINS', 'GF_PATHS_PROVISIONING',
        'AMP_WORKSPACE_ENDPOINT', 'GRAFANA_LOCAL_DASHBOARD_PATH'
    )
    $savedEnvironment = @{}
    foreach ($name in $environmentNames) {
        $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
    }
    try {
        $env:AWS_CONFIG_FILE = $awsConfigPath
        $isolatedCredentialsPath = Join-Path $localRoot 'credentials-empty'
        if (Test-Path -LiteralPath $isolatedCredentialsPath) {
            if ((Get-Item -LiteralPath $isolatedCredentialsPath).Length -ne 0) {
                throw 'The isolated Grafana AWS credentials file must remain empty; refusing static credentials.'
            }
        } else {
            [IO.File]::WriteAllText($isolatedCredentialsPath, '', (New-Object Text.UTF8Encoding($false)))
        }
        $env:AWS_SHARED_CREDENTIALS_FILE = $isolatedCredentialsPath
        $env:CREDIT_GRAFANA_AWS_CLI = $awsCommand.Source
        $env:CREDIT_GRAFANA_AWS_CONFIG = $script:awsConfigSource
        $env:CREDIT_GRAFANA_SHARED_CREDENTIALS = $script:awsCredentialsSource
        $env:AWS_PROFILE = 'grafana-local'
        $env:AWS_REGION = $region
        $env:AWS_SDK_LOAD_CONFIG = 'true'
        [Environment]::SetEnvironmentVariable('AWS_ACCESS_KEY_ID', $null, 'Process')
        [Environment]::SetEnvironmentVariable('AWS_SECRET_ACCESS_KEY', $null, 'Process')
        [Environment]::SetEnvironmentVariable('AWS_SESSION_TOKEN', $null, 'Process')
        $env:GF_AUTH_SIGV4_AUTH_ENABLED = 'true'
        $env:GF_AUTH_ANONYMOUS_ENABLED = 'true'
        $env:GF_AUTH_ANONYMOUS_ORG_ROLE = 'Viewer'
        $env:GF_AUTH_DISABLE_LOGIN_FORM = 'true'
        $env:GF_AUTH_BASIC_ENABLED = 'false'
        $env:GF_SECURITY_DISABLE_INITIAL_ADMIN_CREATION = 'true'
        $env:GF_USERS_ALLOW_SIGN_UP = 'false'
        $env:GF_SECURITY_ALLOW_EMBEDDING = 'false'
        $env:GF_SERVER_HTTP_ADDR = '127.0.0.1'
        $env:GF_SERVER_HTTP_PORT = [string]$port
        $env:GF_SERVER_ROOT_URL = "http://127.0.0.1:$port/"
        $env:GF_SERVER_DOMAIN = '127.0.0.1'
        $env:GF_SERVER_ENFORCE_DOMAIN = 'true'
        $env:GF_PATHS_DATA = $grafanaDataDirectory
        $env:GF_PATHS_LOGS = Join-Path $localRoot 'logs'
        $env:GF_PATHS_PLUGINS = $pluginDirectory
        $env:GF_PATHS_PROVISIONING = $provisioningDirectory
        $env:AMP_WORKSPACE_ENDPOINT = $workspaceEndpoint
        $env:GRAFANA_LOCAL_DASHBOARD_PATH = $dashboardEnv

        foreach ($path in @($env:GF_PATHS_DATA, $env:GF_PATHS_LOGS)) {
            New-Item -ItemType Directory -Path $path -Force | Out-Null
        }
        $startInfo = New-Object Diagnostics.ProcessStartInfo
        $startInfo.FileName = $grafanaExecutable
        $startInfo.Arguments = 'server --homepath "{0}"' -f $grafanaHome
        $startInfo.WorkingDirectory = $grafanaHome
        $startInfo.UseShellExecute = $false
        $startInfo.CreateNoWindow = $true
        $startInfo.EnvironmentVariables.Clear()
        foreach ($name in @('SystemRoot', 'WINDIR', 'TEMP', 'TMP', 'USERPROFILE', 'APPDATA', 'LOCALAPPDATA')) {
            $value = [Environment]::GetEnvironmentVariable($name, 'Process')
            if ($value) { $startInfo.EnvironmentVariables[$name] = $value }
        }
        foreach ($name in $environmentNames) {
            $value = [Environment]::GetEnvironmentVariable($name, 'Process')
            if ($value) { $startInfo.EnvironmentVariables[$name] = $value }
        }
        $startInfo.EnvironmentVariables['PATH'] = "$env:SystemRoot\System32;$env:SystemRoot\System32\WindowsPowerShell\v1.0;$env:SystemRoot"
        $grafanaProcess = [Diagnostics.Process]::Start($startInfo)
        $startedByThisInvocation = $true
        try {
            $process = Get-Process -Id $grafanaProcess.Id
            $pidRecord = '{0}|{1}' -f $process.Id, $process.StartTime.ToUniversalTime().Ticks
            [IO.File]::WriteAllText($pidPath, $pidRecord, (New-Object Text.UTF8Encoding($false)))
        } catch {
            if (-not $grafanaProcess.HasExited) { $grafanaProcess.Kill(); $grafanaProcess.WaitForExit(5000) | Out-Null }
            if (Test-HardenedProcessMarker -Process $grafanaProcess) {
                Remove-Item -LiteralPath $pidPath -Force -ErrorAction SilentlyContinue
            }
            throw
        }
    } finally {
        foreach ($name in $environmentNames) {
            [Environment]::SetEnvironmentVariable($name, $savedEnvironment[$name], 'Process')
        }
    }
}

$ready = $false
for ($attempt = 0; $attempt -lt 30; $attempt++) {
    try {
        $health = Invoke-RestMethod -Uri $healthUrl -TimeoutSec 3
        if ($health.database -eq 'ok') {
            $ready = $true
            break
        }
    } catch {
        Start-Sleep -Seconds 2
    }
}
if (-not $ready) {
    if ($startedByThisInvocation) { Stop-OwnedGrafanaProcess -Process $grafanaProcess }
    throw "Grafana did not become healthy. Review local logs at $(Join-Path $localRoot 'logs')."
}

$dashboardFound = $false
for ($attempt = 0; $attempt -lt 15; $attempt++) {
    try {
        $search = Invoke-RestMethod -Uri "http://127.0.0.1:$port/api/search?query=Credit%20Intelligence%20PoC" -TimeoutSec 10
        if ($search | Where-Object { $_.uid -eq 'credit-intelligence-poc' }) {
            $dashboardFound = $true
            break
        }
    } catch {
        Start-Sleep -Seconds 2
    }
    Start-Sleep -Seconds 2
}
if (-not $dashboardFound) {
    if ($startedByThisInvocation) { Stop-OwnedGrafanaProcess -Process $grafanaProcess }
    throw 'Grafana is healthy but the Credit Intelligence dashboard was not provisioned.'
}
$dashboard = $search | Where-Object { $_.uid -eq 'credit-intelligence-poc' } | Select-Object -First 1

$ampHealth = $null
for ($attempt = 0; $attempt -lt 6; $attempt++) {
    try {
        $ampHealth = Get-AmpJobHealth
        if ($ampHealth.Healthy) {
            break
        }
    } catch {
        Start-Sleep -Seconds 5
    }
}
if ($null -eq $ampHealth -or -not $ampHealth.Healthy) {
    if ($startedByThisInvocation) { Stop-OwnedGrafanaProcess -Process $grafanaProcess }
    throw "Grafana is running, but AMP does not expose the Java request metric series needed to verify the datasource. Review local Grafana logs."
}

try {
    if (-not (Test-LocalGrafanaListener -ProcessId $process.Id)) {
        throw 'Grafana listener is not owned by this process or is not restricted to loopback.'
    }
} catch {
    if ($startedByThisInvocation) { Stop-OwnedGrafanaProcess -Process $grafanaProcess }
    throw
}

[pscustomobject]@{
    Status = 'ready'
    Version = $health.version
    Dashboard = 'Credit Intelligence PoC'
    AmpJobs = ($ampHealth.Jobs -join ', ')
    MissingAmpJobs = ($ampHealth.MissingJobs -join ', ')
    UnknownAmpJobs = ($ampHealth.UnknownJobs -join ', ')
    Url = "http://127.0.0.1:$port$($dashboard.url)"
    BoundTo = '127.0.0.1'
}
} finally {
    if ($mutexAcquired) { $startupMutex.ReleaseMutex() }
    $startupMutex.Dispose()
}
