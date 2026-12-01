param(
  [string]$OutputRoot = "dist/web",
  [string]$Version,
  [string]$Build = "1"
)

$ErrorActionPreference = "Stop"
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "../..")).Path
$appRoot = Join-Path $repoRoot $OutputRoot
$webRoot = Join-Path $appRoot "app"

if (-not (Test-Path (Join-Path $webRoot "index.html"))) {
  throw "Web build not found at $webRoot. Run deploy/ubuntu/build_web_portals.sh first."
}

if (-not $Version) {
  $line = Get-Content (Join-Path $repoRoot "pubspec.yaml") |
    Where-Object { $_ -match '^version:\s*' } | Select-Object -First 1
  if (-not $line) { throw "Could not determine version from pubspec.yaml." }
  $raw = ($line -replace '^version:\s*', '').Trim()
  $parts = $raw.Split('+', 2)
  $Version = $parts[0]
  if ($parts.Count -gt 1 -and $Build -eq "1") { $Build = $parts[1] }
}

$safeVersion = $Version -replace '[^0-9A-Za-z._-]', '-'
$safeBuild = $Build -replace '[^0-9A-Za-z._-]', '-'
$packageName = "RemoteAISync-web-$safeVersion`+$safeBuild.zip"
$packagePath = Join-Path $appRoot $packageName

& (Join-Path $repoRoot 'tooling/package_release_zip.ps1') -SourceDirectory $webRoot -DestinationPath $packagePath

Write-Output "Web release package: $packagePath"
Write-Output "Upload this ZIP in the release portal as product=client, target=web."
