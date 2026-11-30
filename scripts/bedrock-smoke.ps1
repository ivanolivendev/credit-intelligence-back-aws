param(
    [string]$ExistingProposalId,
    [ValidateRange(60, 300)]
    [int]$TimeoutSeconds = 300
)

$ErrorActionPreference = 'Stop'
$region = 'us-east-2'
$profile = 'credit-demo'
$account = '526808519005'
$cluster = 'credit-intelligence-cluster'
$username = 'poc.analyst@example.com'
$userPoolId = 'us-east-2_SjumT3qQB'
$clientId = '5ee1lh6ag4lofdbsed4jdigg7r'
$proposalId = $null
$stage = 'AWS identity'
$plainPassword = $null
$passwordPointer = [IntPtr]::Zero
$accessToken = $null
$authBody = $null
$createdObjectKey = $null
$extractKeyPath = $null
$expressionValuesPath = $null

function Invoke-AwsJson {
    param([Parameter(Mandatory = $true)][string[]]$Arguments)

    $previousErrorActionPreference = $ErrorActionPreference
    try {
        # Windows PowerShell 5.1 promotes native stderr to a terminating
        # RemoteException when ErrorActionPreference is Stop, even on exit 0.
        $ErrorActionPreference = 'Continue'
        $captured = @(& aws @Arguments 2>&1)
        $exitCode = $LASTEXITCODE
        $stderrLines = @($captured | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] })
        $raw = @($captured | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] })
        if ($exitCode -ne 0) {
            $stderr = ($stderrLines | ForEach-Object { $_.Exception.Message }) -join [Environment]::NewLine
            $match = [regex]::Match($stderr, 'An error occurred \(([^)]+)\) when calling ([^:]+)')
            if ($match.Success) {
                throw "AWS CLI request failed ($($match.Groups[1].Value)) during $($match.Groups[2].Value)."
            }
            $safeStderr = ($stderr -split '[\r\n]+' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -First 1)
            $safeStderr = $safeStderr -replace 'https?://[^\s]+', '[URL]' -replace '(?i)(password|token|secret|access.?key)\s*[:= ]\s*[^\s]+', '$1=[REDACTED]' -replace '\b(AKIA|ASIA)[A-Z0-9]{12,}\b', '[REDACTED]'
            if ($safeStderr.Length -gt 140) { $safeStderr = $safeStderr.Substring(0, 140) }
            $script:lastAwsStderr = $safeStderr
            throw 'AWS CLI request failed.'
        }
    } finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }
    $jsonText = $raw -join [Environment]::NewLine
    if ([string]::IsNullOrWhiteSpace($jsonText)) {
        throw "AWS CLI returned empty JSON for $($Arguments[0]) $($Arguments[1])."
    }
    try {
        return ($jsonText | ConvertFrom-Json)
    } catch {
        throw "AWS CLI returned invalid JSON for $($Arguments[0]) $($Arguments[1]) ($($jsonText.Length) chars)."
    }
}

function Get-TaskSetting {
    param(
        [Parameter(Mandatory = $true)][string]$TaskDefinition,
        [Parameter(Mandatory = $true)][string]$Name
    )

    $definition = Invoke-AwsJson @(
        'ecs', 'describe-task-definition', '--task-definition', $TaskDefinition,
        '--region', $region, '--profile', $profile, '--output', 'json'
    )
    $value = ($definition.taskDefinition.containerDefinitions[0].environment |
        Where-Object { $_.name -eq $Name } | Select-Object -First 1).value
    if ([string]::IsNullOrWhiteSpace($value)) {
        throw "Missing task setting: $Name"
    }
    return $value
}

function Get-QueueDepth {
    param([Parameter(Mandatory = $true)][string]$QueueUrl)

    $attributes = Invoke-AwsJson @(
        'sqs', 'get-queue-attributes', '--queue-url', $QueueUrl,
        '--attribute-names', 'ApproximateNumberOfMessages', 'ApproximateNumberOfMessagesNotVisible',
        '--region', $region, '--profile', $profile, '--output', 'json'
    )
    return ([int]$attributes.Attributes.ApproximateNumberOfMessages +
        [int]$attributes.Attributes.ApproximateNumberOfMessagesNotVisible)
}

function Get-HttpStatus {
    param([Parameter(Mandatory = $true)]$ErrorRecord)

    if ($ErrorRecord.Exception.Response) {
        return [int]$ErrorRecord.Exception.Response.StatusCode
    }
    return 0
}

try {
    $actualAccount = & aws sts get-caller-identity --region $region --profile $profile --query Account --output text 2>$null
    if ($LASTEXITCODE -ne 0 -or $actualAccount -ne $account) {
        throw 'AWS profile is unavailable or targets a different account.'
    }

    $services = Invoke-AwsJson @(
        'ecs', 'describe-services', '--cluster', $cluster,
        '--services', 'credit-intelligence-java', 'credit-intelligence-python',
        '--region', $region, '--profile', $profile, '--output', 'json'
    )
    if ($services.services.Count -ne 2 -or
        @($services.services | Where-Object { $_.status -ne 'ACTIVE' -or $_.desiredCount -ne 1 -or $_.runningCount -ne 1 }).Count -gt 0) {
        throw 'Expected Java and Python ECS services to be ACTIVE at 1/1.'
    }

    $pythonService = $services.services | Where-Object { $_.serviceName -eq 'credit-intelligence-python' }
    $taskDefinition = $pythonService.taskDefinition
    $requestQueue = Get-TaskSetting $taskDefinition 'APP_SQS_REQUESTS_URL'
    $resultQueue = Get-TaskSetting $taskDefinition 'APP_SQS_RESULTS_URL'
    $table = Get-TaskSetting $taskDefinition 'APP_DYNAMODB_TABLE'
    if ((Get-QueueDepth $requestQueue) -ne 0 -or (Get-QueueDepth $resultQueue) -ne 0) {
        throw 'SQS queues are not empty; stopping to keep this smoke attributable.'
    }

    $api = & aws apigatewayv2 get-apis --region $region --profile $profile `
        --query "Items[?Name=='credit-intelligence-api'].ApiEndpoint | [0]" --output text 2>$null
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($api) -or $api -eq 'None') {
        throw 'Could not resolve the approved API Gateway endpoint.'
    }

    $stage = 'Cognito sign-in'
    $securePassword = Read-Host 'Senha do usuário sintético analyst' -AsSecureString
    $passwordPointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($securePassword)
    $plainPassword = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($passwordPointer)
    $authBody = @{
        AuthFlow = 'USER_PASSWORD_AUTH'
        ClientId = $clientId
        AuthParameters = @{ USERNAME = $username; PASSWORD = $plainPassword }
    } | ConvertTo-Json -Compress -Depth 4
    $auth = Invoke-RestMethod -UseBasicParsing -Method Post `
        -Uri "https://cognito-idp.$region.amazonaws.com/" `
        -Headers @{
            'X-Amz-Target' = 'AWSCognitoIdentityProviderService.InitiateAuth'
            'Content-Type' = 'application/x-amz-json-1.1'
        } -Body $authBody
    $accessToken = $auth.AuthenticationResult.AccessToken
    if ([string]::IsNullOrWhiteSpace($accessToken)) {
        throw 'Cognito did not return an access token.'
    }
    $headers = @{ Authorization = "Bearer $accessToken"; 'X-Correlation-Id' = [guid]::NewGuid().ToString() }

    if ($ExistingProposalId) {
        if ($ExistingProposalId -notmatch '^[0-9a-fA-F-]{36}$') {
            throw 'ExistingProposalId must be a proposal UUID.'
        }
        $proposalId = $ExistingProposalId
    } else {
        $stage = 'Synthetic proposal and upload URL'
        $fixture = Join-Path $PSScriptRoot '..\contracts\fixtures\synthetic-credit-application.pdf'
        if (-not (Test-Path -LiteralPath $fixture)) {
            throw 'The checked-in synthetic PDF fixture is missing.'
        }
        $upload = Invoke-RestMethod -UseBasicParsing -Method Post -Uri "$api/proposals/uploads" `
            -Headers $headers -ContentType 'application/json' `
            -Body (@{ fileName = 'synthetic-credit-application.pdf'; contentType = 'application/pdf' } | ConvertTo-Json -Compress)
        $stage = 'Synthetic fixture upload'
        $uploadResponse = Invoke-WebRequest -UseBasicParsing -Method Put -Uri $upload.uploadUrl `
            -ContentType 'application/pdf' -InFile $fixture
        if ([int]$uploadResponse.StatusCode -notin @(200, 204)) {
            throw 'The synthetic PDF upload did not succeed.'
        }

        $stage = 'Synthetic proposal submission'
        $proposalId = $upload.proposalId
        if ([string]::IsNullOrWhiteSpace($proposalId)) {
            throw 'The API did not return a proposal ID.'
        }

        $stage = 'Extraction submit'
        $null = Invoke-RestMethod -UseBasicParsing -Method Post -Uri "$api/proposals/$proposalId/submit" -Headers $headers
    }
    $stage = 'Extraction worker'
    $attempts = [Math]::Ceiling($TimeoutSeconds / 3)
    if ($ExistingProposalId) {
        # Resume mode is used only for a proposal whose extraction was verified separately.
        $extractRecord = @{ payload = @{ status = 'SUCCESS' } }
    } else {
        $extractKey = @{ operationRevision = @{ S = "extract-$proposalId-r1#1" } } | ConvertTo-Json -Compress -Depth 4
        $extractKeyPath = Join-Path ([IO.Path]::GetTempPath()) ("bedrock-smoke-extract-key-$([guid]::NewGuid().ToString('N')).json")
        $utf8WithoutBom = New-Object System.Text.UTF8Encoding($false)
        [IO.File]::WriteAllText($extractKeyPath, $extractKey, $utf8WithoutBom)
        $extractRecord = $null
        for ($i = 0; $i -lt $attempts; $i++) {
            $record = Invoke-AwsJson @(
                'dynamodb', 'get-item', '--table-name', $table, '--key', "file://$extractKeyPath",
                '--consistent-read', '--region', $region, '--profile', $profile, '--output', 'json'
            )
            if ($record.Item.status.S -eq 'COMPLETED' -and
                -not [string]::IsNullOrWhiteSpace($record.Item.resultJson.S)) {
                try {
                    $candidateResult = $record.Item.resultJson.S | ConvertFrom-Json
                } catch {
                    $candidateResult = $null
                }
                if ($candidateResult.payload.status -eq 'SUCCESS') {
                    $extractRecord = $candidateResult
                    break
                }
                if ($candidateResult.payload.status -eq 'FAILURE') {
                    $errorCode = $candidateResult.payload.errorCode
                    if ([string]::IsNullOrWhiteSpace($errorCode)) { $errorCode = 'UNKNOWN' }
                    throw "Synthetic PDF extraction failed: $errorCode."
                }
            }
            Start-Sleep -Seconds 3
        }
    }
    if (-not $extractRecord -or $extractRecord.payload.status -ne 'SUCCESS') {
        throw 'Synthetic PDF extraction did not complete successfully before timeout.'
    }

    $stage = 'Java extraction result consumption'
    $proposalDetail = $null
    for ($i = 0; $i -lt $attempts; $i++) {
        $proposalDetail = Invoke-RestMethod -UseBasicParsing -Method Get `
            -Uri "$api/proposals/$proposalId" -Headers $headers
        if ($proposalDetail.extractionStatus -eq 'COMPLETED') { break }
        if ($proposalDetail.extractionStatus -eq 'FAILED') {
            $errorCode = $proposalDetail.extractionErrorCode
            if ([string]::IsNullOrWhiteSpace($errorCode)) { $errorCode = 'EXTRACTION_FAILED' }
            throw "Java rejected PDF extraction result: $errorCode."
        }
        Start-Sleep -Seconds 3
    }
    if (-not $proposalDetail -or $proposalDetail.extractionStatus -ne 'COMPLETED') {
        throw 'Java did not persist the completed extraction before timeout.'
    }

    $stage = 'Proposal analysis request'
    $analysisBody = @{
        monthlyIncome = 5000
        monthlyExpenses = 1200
        monthlyObligations = 0
        requestedInstallment = 0
    } | ConvertTo-Json -Compress
    $analysis = $null
    for ($i = 0; $i -lt $attempts; $i++) {
        try {
            $analysis = Invoke-RestMethod -UseBasicParsing -Method Post `
                -Uri "$api/proposals/$proposalId/analyze" -Headers $headers `
                -ContentType 'application/json' -Body $analysisBody
            break
        } catch {
            $httpStatus = Get-HttpStatus $_
            if ($httpStatus -ne 500) {
                throw "Analysis endpoint returned HTTP $httpStatus."
            }
            Start-Sleep -Seconds 3
        }
    }
    if (-not $analysis) {
        throw 'The proposal did not reach COMPLETED extraction state before timeout.'
    }

    $stage = 'Bedrock worker and result queue'
    $expressionValues = @{ ':proposal' = @{ S = $proposalId } } | ConvertTo-Json -Compress -Depth 4
    $expressionValuesPath = Join-Path ([IO.Path]::GetTempPath()) ("bedrock-smoke-expression-values-$([guid]::NewGuid().ToString('N')).json")
    $utf8WithoutBom = New-Object System.Text.UTF8Encoding($false)
    [IO.File]::WriteAllText($expressionValuesPath, $expressionValues, $utf8WithoutBom)
    $bedrockSucceeded = $false
    for ($i = 0; $i -lt $attempts; $i++) {
        $scan = Invoke-AwsJson @(
            'dynamodb', 'scan', '--table-name', $table,
            '--filter-expression', 'contains(operationRevision, :proposal)',
            '--expression-attribute-values', "file://$expressionValuesPath",
            '--consistent-read', '--region', $region, '--profile', $profile, '--output', 'json'
        )
        foreach ($item in @($scan.Items)) {
            if ($item.operationRevision.S -like "explain-$proposalId-*") {
                $result = $item.resultJson.S | ConvertFrom-Json
                if ($result.payload.status -eq 'FAILURE') {
                    throw "Bedrock worker returned $($result.payload.errorCode)."
                }
                if ($result.type -eq 'AI_ANALYSIS_RESULT' -and $result.payload.status -eq 'SUCCESS') {
                    $bedrockSucceeded = $true
                    break
                }
            }
        }
        if ($bedrockSucceeded) { break }
        Start-Sleep -Seconds 3
    }
    if (-not $bedrockSucceeded) {
        throw 'Bedrock result did not complete successfully before timeout.'
    }

    $queuesDrained = $false
    for ($i = 0; $i -lt [Math]::Ceiling(30 / 3); $i++) {
        if ((Get-QueueDepth $requestQueue) -eq 0 -and (Get-QueueDepth $resultQueue) -eq 0) {
            $queuesDrained = $true
            break
        }
        Start-Sleep -Seconds 3
    }
    if (-not $queuesDrained) {
        throw 'Bedrock succeeded, but SQS queues did not drain; inspect the result consumer.'
    }

    if ($ExistingProposalId) {
        Write-Output 'EXTRACTION=REUSED'
    } else {
        Write-Output 'EXTRACTION=SUCCESS'
    }
    Write-Output 'ANALYSIS=SUCCESS'
    Write-Output 'BEDROCK_WORKER=SUCCESS'
    Write-Output 'RESULT_QUEUE_DRAINED=YES'
    Write-Output "SYNTHETIC_PROPOSAL=$proposalId"
} catch {
    $caughtError = $_
    $httpStatus = Get-HttpStatus $caughtError
    if ($httpStatus -gt 0) {
        Write-Output "SMOKE_FAILED_STAGE=$stage HTTP=$httpStatus"
    } else {
        Write-Output "SMOKE_FAILED_STAGE=$stage"
    }
    if ($caughtError.Exception.Message -match '^AWS CLI request failed \(([^)]+)\) during ([^.]+)\.$') {
        Write-Output "SMOKE_AWS_ERROR=$($Matches[1]) OPERATION=$($Matches[2])"
    } elseif ($caughtError.Exception.Message -match '^AWS CLI returned (empty|invalid) JSON for ([a-z-]+) ([a-z-]+)(?: \((\d+) chars\))?\.$') {
        Write-Output "SMOKE_AWS_RESPONSE=$($Matches[1]) OPERATION=$($Matches[2]) $($Matches[3]) LENGTH=$($Matches[4])"
    } elseif ($caughtError.Exception.Message -match '^Synthetic PDF extraction failed: ([A-Z0-9_]+)\.$') {
        Write-Output "SMOKE_EXTRACTION_ERROR=$($Matches[1])"
    }
    if ($script:lastAwsStderr) { Write-Output "SMOKE_AWS_DETAIL=$script:lastAwsStderr" }
    if ($proposalId) { Write-Output "SYNTHETIC_PROPOSAL=$proposalId" }
    exit 1
} finally {
    if ($extractKeyPath) { Remove-Item -LiteralPath $extractKeyPath -Force -ErrorAction SilentlyContinue }
    if ($expressionValuesPath) { Remove-Item -LiteralPath $expressionValuesPath -Force -ErrorAction SilentlyContinue }
    if ($passwordPointer -ne [IntPtr]::Zero) {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($passwordPointer)
    }
    Remove-Variable securePassword, plainPassword, authBody, auth, accessToken, headers, analysisBody, analysis, result, extractRecord -ErrorAction SilentlyContinue
}
