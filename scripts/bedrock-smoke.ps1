param(
    [string]$ExistingProposalId,
    [ValidateRange(60, 300)]
    [int]$TimeoutSeconds = 180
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

function Invoke-AwsJson {
    param([Parameter(Mandatory = $true)][string[]]$Arguments)

    $raw = & aws @Arguments 2>$null
    if ($LASTEXITCODE -ne 0) {
        throw 'AWS CLI request failed.'
    }
    return (($raw -join [Environment]::NewLine) | ConvertFrom-Json)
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
    $bucket = Get-TaskSetting $taskDefinition 'APP_S3_BUCKET'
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
        $stage = 'Synthetic fixture upload'
        $fixture = Join-Path $PSScriptRoot '..\contracts\fixtures\synthetic-credit-application.pdf'
        if (-not (Test-Path -LiteralPath $fixture)) {
            throw 'The checked-in synthetic PDF fixture is missing.'
        }
        $createdObjectKey = "proposals/synthetic/bedrock-smoke/$([guid]::NewGuid().ToString('N')).pdf"
        $null = & aws s3 cp $fixture "s3://$bucket/$createdObjectKey" --region $region --profile $profile 2>$null
        if ($LASTEXITCODE -ne 0) {
            throw 'Could not upload the synthetic fixture to the approved bucket.'
        }

        $stage = 'Synthetic proposal creation'
        $proposal = Invoke-RestMethod -UseBasicParsing -Method Post -Uri "$api/proposals" `
            -Headers $headers -ContentType 'application/json' `
            -Body (@{ documentKey = $createdObjectKey } | ConvertTo-Json -Compress)
        $proposalId = $proposal.proposalId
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
        $extractRecord = $null
        for ($i = 0; $i -lt $attempts; $i++) {
            $record = Invoke-AwsJson @(
                'dynamodb', 'get-item', '--table-name', $table, '--key', $extractKey,
                '--consistent-read', '--region', $region, '--profile', $profile, '--output', 'json'
            )
            if ($record.Item.status.S -eq 'COMPLETED') {
                $extractRecord = $record.Item.resultJson.S | ConvertFrom-Json
                break
            }
            Start-Sleep -Seconds 3
        }
    }
    if (-not $extractRecord -or $extractRecord.payload.status -ne 'SUCCESS') {
        throw 'Synthetic PDF extraction did not complete successfully before timeout.'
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
    $bedrockSucceeded = $false
    for ($i = 0; $i -lt $attempts; $i++) {
        $scan = Invoke-AwsJson @(
            'dynamodb', 'scan', '--table-name', $table,
            '--filter-expression', 'contains(operationRevision, :proposal)',
            '--expression-attribute-values', $expressionValues,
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
    $httpStatus = Get-HttpStatus $_
    if ($httpStatus -gt 0) {
        Write-Output "SMOKE_FAILED_STAGE=$stage HTTP=$httpStatus"
    } else {
        Write-Output "SMOKE_FAILED_STAGE=$stage"
    }
    if ($proposalId) { Write-Output "SYNTHETIC_PROPOSAL=$proposalId" }
    exit 1
} finally {
    if ($passwordPointer -ne [IntPtr]::Zero) {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($passwordPointer)
    }
    Remove-Variable securePassword, plainPassword, authBody, auth, accessToken, headers, analysisBody, analysis, result, extractRecord -ErrorAction SilentlyContinue
}
