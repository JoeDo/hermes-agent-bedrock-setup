# Copy the temporary AWS credentials set in this session into Hermes's .env, then restart the
# gateway: it re-reads .env each turn, but Bedrock clients it already built keep the old credentials.
# Wrapped in a script block so `irm ... | iex` doesn't leak variables or $ErrorActionPreference
# into the caller's session.
& {
    $ErrorActionPreference = 'Stop'
    $vars = 'AWS_ACCESS_KEY_ID', 'AWS_SECRET_ACCESS_KEY', 'AWS_SESSION_TOKEN'
    foreach ($v in $vars) {
        if (-not [Environment]::GetEnvironmentVariable($v)) { throw "$v is not set in this session" }
    }
    if (-not (Get-Command hermes -ErrorAction SilentlyContinue)) { throw 'hermes is not on PATH' }

    # Make hermes (Python) print UTF-8 and have PowerShell decode it as UTF-8, so a profile path
    # with non-ASCII characters (e.g. C:\Users\José) survives the round trip.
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
    # per region).
    $region = if ($env:AWS_REGION) { $env:AWS_REGION } else { $env:AWS_DEFAULT_REGION }
    if (-not $region) {
        $saved = $existing | Where-Object { $_ -match '^\s*(export\s+)?AWS_REGION\s*=' } | Select-Object -Last 1
        if ($saved) { $region = ($saved -replace '^[^=]*=', '').Trim().Trim('"', "'") }
    }
    if (-not $region -and (Get-Command aws -ErrorAction SilentlyContinue)) {
        # Windows PowerShell 5.1 turns native stderr into a terminating error under 'Stop'.
        $ErrorActionPreference = 'Continue'
        $region = "$(aws configure get region 2>$null)".Trim()
        $ErrorActionPreference = 'Stop'
    }
    if (-not $region) {
        $region = 'us-east-1'
        Write-Warning 'no region found; defaulting to us-east-1 (set $env:AWS_REGION to override)'
    }

    $pattern = '^\s*(export\s+)?(AWS_REGION|AWS_DEFAULT_REGION|' + ($vars -join '|') + ')\s*='
    $lines = @($existing | Where-Object { $_ -notmatch $pattern })
    $lines += "AWS_REGION=$region"
    $lines += $vars | ForEach-Object { "$_=$([Environment]::GetEnvironmentVariable($_))" }
    # WriteAllLines writes UTF-8 without a BOM on both Windows PowerShell 5.1 and PowerShell 7.
    [IO.File]::WriteAllLines($envFile, [string[]]$lines)
    Write-Host "Saved AWS credentials to $envFile"

    hermes gateway restart
    if ($LASTEXITCODE -ne 0) { throw "hermes gateway restart failed (exit $LASTEXITCODE); restart it manually" }
}
