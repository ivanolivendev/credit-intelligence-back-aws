param(
    [string]$ExistingProposalId = '0d65a7ce-a30c-475d-ba41-9b48708b569c',
    [string]$Profile = 'credit-demo',
    [string]$PasswordFile
)

$ErrorActionPreference = 'Stop'
$region = 'us-east-2'
$account = '526808519005'
$username = 'poc.analyst@example.com'
$userPoolClientId = '5ee1lh6ag4lofdbsed4jdigg7r'
$passwordPointer = [IntPtr]::Zero
$plainPassword = $null
$authBody = $null
$accessToken = $null

function Get-HttpStatus {
    param([Parameter(Mandatory = $true)]$ErrorRecord)

    if ($ErrorRecord.Exception.Response) {
        return [int]$ErrorRecord.Exception.Response.StatusCode
    }
    return 0
}

try {
    if ($ExistingProposalId -notmatch '^[0-9a-fA-F-]{36}$') {
        throw 'ExistingProposalId must be a proposal UUID.'
    }

    $actualAccount = & aws sts get-caller-identity --region $region --profile $Profile --query Account --output text 2>$null
    if ($LASTEXITCODE -ne 0 -or $actualAccount -ne $account) {
        throw 'AWS profile is unavailable or targets a different account.'
    }

    $api = & aws apigatewayv2 get-apis --region $region --profile $Profile `
        --query "Items[?Name=='credit-intelligence-api'].ApiEndpoint | [0]" --output text 2>$null
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($api) -or $api -eq 'None') {
        throw 'Could not resolve the approved API Gateway endpoint.'
    }

    if ($PasswordFile) {
        if (-not (Test-Path -LiteralPath $PasswordFile -PathType Leaf)) {
            throw 'PasswordFile was not found.'
        }
        $passwordText = [System.IO.File]::ReadAllText((Resolve-Path -LiteralPath $PasswordFile)).TrimEnd("`r", "`n")
        if ([string]::IsNullOrWhiteSpace($passwordText)) {
            throw 'PasswordFile is empty.'
        }
        $securePassword = ConvertTo-SecureString $passwordText -AsPlainText -Force
        Remove-Variable passwordText -ErrorAction SilentlyContinue
    } else {
        $securePassword = Read-Host 'Senha do usuário sintético analyst' -AsSecureString
    }
    $passwordPointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($securePassword)
    $plainPassword = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($passwordPointer)
    $authBody = @{
        AuthFlow = 'USER_PASSWORD_AUTH'
        ClientId = $userPoolClientId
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

    $cases = @(
        @{ Name = 'COMPLETE'; Cpf = '11144477735'; ExpectedStatus = 202 },
        @{ Name = 'CLEAN'; Cpf = '52998224725'; ExpectedStatus = 202 },
        @{ Name = 'UNAVAILABLE'; Cpf = '50250250284'; ExpectedStatus = 503 }
    )
    $headers = @{ Authorization = "Bearer $accessToken" }
    foreach ($case in $cases) {
        $statusCode = 0
        $body = $null
        try {
            $response = Invoke-WebRequest -UseBasicParsing -Method Post `
                -Uri "$api/proposals/$ExistingProposalId/bureau" -Headers $headers `
                -ContentType 'application/json' -Body (@{ cpf = $case.Cpf } | ConvertTo-Json -Compress)
            $statusCode = [int]$response.StatusCode
            $body = $response.Content | ConvertFrom-Json
        } catch {
            $statusCode = Get-HttpStatus $_
        }

        $passed = $statusCode -eq $case.ExpectedStatus
        if ($passed -and $case.ExpectedStatus -eq 202) {
            $passed = $body.status -eq 'AVAILABLE'
        }
        if (-not $passed) {
            Write-Output "BUREAU_CASE_$($case.Name)=FAIL HTTP=$statusCode"
            exit 1
        }
        Write-Output "BUREAU_CASE_$($case.Name)=PASS HTTP=$statusCode"
    }
    Write-Output 'BUREAU_SMOKE=PASS'
} catch {
    $httpStatus = Get-HttpStatus $_
    if ($httpStatus -gt 0) {
        Write-Output "BUREAU_SMOKE_FAILED HTTP=$httpStatus"
    } else {
        Write-Output 'BUREAU_SMOKE_FAILED'
    }
    exit 1
} finally {
    if ($passwordPointer -ne [IntPtr]::Zero) {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($passwordPointer)
    }
    Remove-Variable securePassword, passwordText, plainPassword, authBody, auth, accessToken, headers, response, body -ErrorAction SilentlyContinue
}
