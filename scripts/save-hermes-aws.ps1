# Copy the temporary AWS credentials set in this session into Hermes's .env, then restart the
# gateway: it re-reads .env each turn, but Bedrock clients it already built keep the old credentials.
# Wrapped in a script block so `irm ... | iex` doesn't leak variables or $ErrorActionPreference
# into the caller's session.
& {
    $ErrorActionPreference = 'Stop'
    $region = if ($env:AWS_REGION) { $env:AWS_REGION } else { $env:AWS_DEFAULT_REGION }
    if (-not $region) { throw 'neither AWS_REGION nor AWS_DEFAULT_REGION is set in this session' }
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

    $pattern = '^\s*(export\s+)?(AWS_REGION|AWS_DEFAULT_REGION|' + ($vars -join '|') + ')\s*='
    $lines = @()
    if (Test-Path -LiteralPath $envFile) {
        # ReadAllLines defaults to UTF-8; Get-Content on Windows PowerShell 5.1 reads BOM-less
        # files as ANSI and would corrupt any non-ASCII content when written back.
        $lines = @([IO.File]::ReadAllLines($envFile) | Where-Object { $_ -notmatch $pattern })
    } else {
        $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $envFile)
    }
    $lines += "AWS_REGION=$region"
    $lines += $vars | ForEach-Object { "$_=$([Environment]::GetEnvironmentVariable($_))" }
    # WriteAllLines writes UTF-8 without a BOM on both Windows PowerShell 5.1 and PowerShell 7.
    [IO.File]::WriteAllLines($envFile, [string[]]$lines)
    Write-Host "Saved AWS credentials to $envFile"

    hermes gateway restart
    if ($LASTEXITCODE -ne 0) { throw "hermes gateway restart failed (exit $LASTEXITCODE); restart it manually" }
}
