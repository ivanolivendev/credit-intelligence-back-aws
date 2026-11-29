$ErrorActionPreference = 'Stop'
$awsCliPath = $env:CREDIT_GRAFANA_AWS_CLI
$configPath = $env:CREDIT_GRAFANA_AWS_CONFIG
$credentialsPath = $env:CREDIT_GRAFANA_SHARED_CREDENTIALS
$profileName = 'credit-demo'
if (-not $awsCliPath -or -not $configPath -or -not $credentialsPath) {
    [Console]::Error.WriteLine('Grafana AWS credential helper is missing its validated configuration.')
    exit 1
}
$env:AWS_CONFIG_FILE = $configPath
$env:AWS_SHARED_CREDENTIALS_FILE = $credentialsPath
& $awsCliPath configure export-credentials --profile $profileName --format process
if ($LASTEXITCODE -ne 0) {
    exit $LASTEXITCODE
}
