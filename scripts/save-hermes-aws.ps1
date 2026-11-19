# Copy the temporary AWS credentials set in this session into Hermes's .env, then restart the
# gateway: it re-reads .env each turn, but Bedrock clients it already built keep the old credentials.
$ErrorActionPreference = 'Stop'
$region = if ($env:AWS_REGION) { $env:AWS_REGION } else { $env:AWS_DEFAULT_REGION }
if (-not $region) { throw 'neither AWS_REGION nor AWS_DEFAULT_REGION is set in this session' }
$vars = 'AWS_ACCESS_KEY_ID', 'AWS_SECRET_ACCESS_KEY', 'AWS_SESSION_TOKEN'
foreach ($v in $vars) {
    if (-not [Environment]::GetEnvironmentVariable($v)) { throw "$v is not set in this session" }
}
$envFile = (hermes config env-path | Select-Object -Last 1)
if ($LASTEXITCODE -ne 0 -or -not $envFile) { throw 'could not get the Hermes .env path; is hermes on PATH?' }
$envFile = $envFile.Trim()
$pattern = '^(export )?(AWS_REGION|AWS_DEFAULT_REGION|' + ($vars -join '|') + ')='
$lines = @()
if (Test-Path -LiteralPath $envFile) {
    $lines = @(Get-Content -LiteralPath $envFile | Where-Object { $_ -notmatch $pattern })
}
$lines += "AWS_REGION=$region"
$lines += $vars | ForEach-Object { "$_=$([Environment]::GetEnvironmentVariable($_))" }
# WriteAllLines writes UTF-8 without a BOM on both Windows PowerShell 5.1 and PowerShell 7.
[IO.File]::WriteAllLines($envFile, [string[]]$lines)
Write-Host "Saved AWS credentials to $envFile"
hermes gateway restart
