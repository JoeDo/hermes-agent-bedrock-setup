# Save the AWS credentials set in this session into the Amazon Bedrock section of Hermes's .env,
# then restart the gateway: it re-reads .env each turn, but Bedrock clients it already built keep
# the old credentials.
#
# Credentials: AWS_ACCESS_KEY_ID + AWS_SECRET_ACCESS_KEY (+ AWS_SESSION_TOKEN for temporary ones),
# or AWS_PROFILE naming a profile in ~/.aws. Only the one in use is written; the other is removed,
# because botocore prefers keys over AWS_PROFILE and stale keys would silently win.
#
# Wrapped in a script block so `irm ... | iex` doesn't leak variables or $ErrorActionPreference
# into the caller's session.
& {
    $ErrorActionPreference = 'Stop'
    $model = 'us.anthropic.claude-sonnet-4-6'

    # Run the AWS CLI without Windows PowerShell 5.1 turning its stderr into a terminating error.
    function Invoke-AwsQuiet {
        $ErrorActionPreference = 'Continue'
        aws @args 2>$null
    }
    $hasAws = [bool](Get-Command aws -ErrorAction SilentlyContinue)

    if ($env:AWS_ACCESS_KEY_ID -or $env:AWS_SECRET_ACCESS_KEY) {
        if (-not $env:AWS_ACCESS_KEY_ID) { throw 'AWS_SECRET_ACCESS_KEY is set but AWS_ACCESS_KEY_ID is not' }
        if (-not $env:AWS_SECRET_ACCESS_KEY) { throw 'AWS_ACCESS_KEY_ID is set but AWS_SECRET_ACCESS_KEY is not' }
        $mode = 'keys'
    } elseif ($env:AWS_PROFILE) {
        $mode = 'profile'
        if ($hasAws -and (@(Invoke-AwsQuiet configure list-profiles) -notcontains $env:AWS_PROFILE)) {
            throw "AWS_PROFILE=$env:AWS_PROFILE is not a profile in your AWS config (see 'aws configure list-profiles')"
        }
    } else {
        throw 'set $env:AWS_ACCESS_KEY_ID and $env:AWS_SECRET_ACCESS_KEY (plus $env:AWS_SESSION_TOKEN), or $env:AWS_PROFILE, in this session first'
    }
    if (-not (Get-Command hermes -ErrorAction SilentlyContinue)) { throw 'hermes is not on PATH' }

    # Make hermes (Python) print UTF-8 and have PowerShell decode it as UTF-8, so a profile path
    # with non-ASCII characters (an accented user name) survives the round trip.
    $oldOutEnc = [Console]::OutputEncoding
    $oldPyEnc = $env:PYTHONIOENCODING
    try {
        [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
        $env:PYTHONIOENCODING = 'utf-8'
        $envFile = hermes config env-path | Select-Object -Last 1
        $code = $LASTEXITCODE
    } finally {
        [Console]::OutputEncoding = $oldOutEnc
        $env:PYTHONIOENCODING = $oldPyEnc
    }
    if ($code -ne 0 -or -not $envFile) { throw 'could not get the Hermes .env path from `hermes config env-path`' }
    # .NET file APIs resolve relative paths against the process cwd, not the PowerShell location.
    $envFile = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath("$envFile".Trim())

    $existing = @()
    if (Test-Path -LiteralPath $envFile) {
        # ReadAllLines defaults to UTF-8; Get-Content on Windows PowerShell 5.1 reads BOM-less
        # files as ANSI and would corrupt any non-ASCII content when written back.
        $existing = @([IO.File]::ReadAllLines($envFile))
    } else {
        $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $envFile)
    }

    # Region: this session's env vars, else the region already saved in Hermes's .env, else the
    # AWS CLI's configured region, else us-east-1 (with a warning, since Bedrock model access is
    # per region). With AWS_PROFILE, that profile's own region goes before the saved one, which
    # may be left over from other credentials.
    $savedRegion = {
        $saved = $existing | Where-Object { $_ -match '^\s*(export\s+)?AWS_REGION\s*=' } | Select-Object -Last 1
        if ($saved) { ($saved -replace '^[^=]*=', '').Trim().Trim('"', "'") }
    }
    $awsRegion = { if ($hasAws) { "$(Invoke-AwsQuiet configure get region)".Trim() } }
    $region = if ($env:AWS_REGION) { $env:AWS_REGION } else { $env:AWS_DEFAULT_REGION }
    $sources = if ($mode -eq 'profile') { $awsRegion, $savedRegion } else { $savedRegion, $awsRegion }
    foreach ($source in $sources) { if (-not $region) { $region = & $source } }
    if (-not $region) {
        $region = 'us-east-1'
        Write-Warning 'no region found; defaulting to us-east-1 (set $env:AWS_REGION to override)'
    }
    if ($region -notlike 'us-*') {
        Write-Warning "region $region is outside the US; the us. inference profile for $model only works from a US region"
    }

    # Keep everything except the AWS settings this script owns and its own section banner (wherever
    # they are, so a rerun replaces the section instead of adding another), minus trailing blank lines
    # and the extra blank line a removed block would leave behind.
    $owned = '^\s*(export\s+)?AWS_(REGION|DEFAULT_REGION|ACCESS_KEY_ID|SECRET_ACCESS_KEY|SESSION_TOKEN|PROFILE)\s*='
    $drop = @{}
    for ($i = 0; $i -lt $existing.Count; $i++) {
        $line = $existing[$i]
        if ($line -match '^# LLM PROVIDER \(Amazon Bedrock\)') {
            $drop[$i] = $true
            if ($i -gt 0 -and $existing[$i - 1] -match '^# =+$') { $drop[$i - 1] = $true }
            if ($i + 1 -lt $existing.Count -and $existing[$i + 1] -match '^# =+$') { $drop[$i + 1] = $true }
        }
        if ($line -match '^# Written by save-hermes-aws' -or $line -match $owned) { $drop[$i] = $true }
    }
    $lines = [Collections.Generic.List[string]]::new()
    $prevBlank = $false; $dropped = $false
    for ($i = 0; $i -lt $existing.Count; $i++) {
        if ($drop[$i]) { $dropped = $true; continue }
        $blank = -not $existing[$i].Trim()
        if ($blank -and $prevBlank -and $dropped) { continue }
        $lines.Add($existing[$i]); $prevBlank = $blank; $dropped = $false
    }
    while ($lines.Count -gt 0 -and -not $lines[$lines.Count - 1].Trim()) { $lines.RemoveAt($lines.Count - 1) }
    if ($lines -match '^\s*(export\s+)?AWS_BEARER_TOKEN_BEDROCK\s*=\s*\S') {
        Write-Warning "AWS_BEARER_TOKEN_BEDROCK is set in $envFile and takes priority over these credentials; remove it to use them"
    }
    if ($lines.Count -gt 0) { $lines.Add('') }

    $lines.Add('# =============================================================================')
    $lines.Add('# LLM PROVIDER (Amazon Bedrock)')
    $lines.Add('# =============================================================================')
    $lines.Add('# Written by save-hermes-aws. Rerun it to refresh expired credentials.')
    $lines.Add("AWS_REGION=$region")
    if ($mode -eq 'keys') {
        $lines.Add("AWS_ACCESS_KEY_ID=$env:AWS_ACCESS_KEY_ID")
        $lines.Add("AWS_SECRET_ACCESS_KEY=$env:AWS_SECRET_ACCESS_KEY")
        if ($env:AWS_SESSION_TOKEN) { $lines.Add("AWS_SESSION_TOKEN=$env:AWS_SESSION_TOKEN") }
    } else {
        $lines.Add("AWS_PROFILE=$env:AWS_PROFILE")
    }
    # WriteAllLines writes UTF-8 without a BOM on both Windows PowerShell 5.1 and PowerShell 7.
    [IO.File]::WriteAllLines($envFile, [string[]]$lines)
    # The desktop chat picker lists Bedrock only when Hermes counts it as explicitly configured, and
    # AWS_PROFILE alone doesn't count; bedrock.region does. It also overrides AWS_REGION, so keep it in sync.
    $null = hermes config set bedrock.region $region
    if ($LASTEXITCODE -ne 0) { throw "hermes config set bedrock.region failed (exit $LASTEXITCODE)" }
    foreach ($setting in @(@('model.provider', 'bedrock'), @('model.default', $model))) {
        $null = hermes config set $setting[0] $setting[1]
        if ($LASTEXITCODE -ne 0) { throw "hermes config set $($setting[0]) failed (exit $LASTEXITCODE)" }
    }
    if ($mode -eq 'keys') {
        Write-Host "Saved AWS credentials to $envFile (region $region, model $model)"
    } else {
        Write-Host "Saved AWS profile '$env:AWS_PROFILE' to $envFile (region $region, model $model)"
    }

    # --detach: without an installed gateway service, restart would otherwise run the new gateway
    # in this window, and closing the window would stop it.
    hermes gateway restart --detach
    if ($LASTEXITCODE -ne 0) { throw "hermes gateway restart failed (exit $LASTEXITCODE); restart it manually" }
}
