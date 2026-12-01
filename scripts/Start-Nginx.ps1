#Requires -Version 7.4
<#
.SYNOPSIS
Hosts the live website checkout read-only in the official Nginx Docker image.
.EXAMPLE
./scripts/Start-Nginx.ps1
.EXAMPLE
./scripts/Start-Nginx.ps1 -Port 8090 -Detached
#>
[CmdletBinding()]
param(
    [ValidateRange(1, 65535)][int] $Port = 8080,
    [ValidateNotNullOrEmpty()][string] $Image = 'nginx:stable-alpine',
    [ValidatePattern('^[a-zA-Z0-9][a-zA-Z0-9_.-]{0,62}$')][string] $ContainerName = 'rsndev-web',
    [switch] $Detached
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$root = [IO.Path]::GetFullPath((Split-Path $PSScriptRoot -Parent))
$docker = (Get-Command docker -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source

function Invoke-Docker([string[]] $DockerArguments) {
    $output = @(& $docker @DockerArguments 2>&1)
    if ($LASTEXITCODE -ne 0) { throw "Docker failed: $($output -join [Environment]::NewLine)" }
    return ($output -join [Environment]::NewLine)
}

if ((Invoke-Docker @('info', '--format', '{{.OSType}}')).Trim() -ne 'linux') {
    throw 'Start a local Docker engine using Linux containers (for example, Docker Desktop).'
}
$existing = Invoke-Docker @('container', 'ls', '--all', '--filter', "name=^/$ContainerName`$", '--format', '{{.ID}}')
if ($existing.Trim()) {
    throw "Container '$ContainerName' already exists. Stop it with 'docker stop $ContainerName' before starting another instance; existing containers are never replaced automatically."
}
foreach ($required in @('index.html', 'resume.html', 'nginx.local.conf')) {
    if (-not (Test-Path -LiteralPath (Join-Path $root $required) -PathType Leaf)) { throw "Missing $required. Generate the resume with resume/scripts/Build-Resume.ps1 if needed." }
}

# Mount the live checkout read-only; Nginx blocks private/source paths over HTTP.
# Docker --mount parses CSV, so quote its source field to support spaces/commas.
$config = Join-Path $root 'nginx.local.conf'
$sourceField = '"source=' + $root.Replace('"', '""') + '"'
$configField = '"source=' + $config.Replace('"', '""') + '"'
$mounts = @(
    '--mount', "type=bind,$sourceField,target=/usr/share/nginx/html,readonly",
    '--mount', "type=bind,$configField,target=/etc/nginx/nginx.conf,readonly"
)
Write-Host "Checking Nginx configuration using $Image (Docker pulls the image if missing)..."
$null = Invoke-Docker (@('run', '--rm', '--entrypoint', 'nginx') + $mounts + @($Image, '-t'))
$containerId = $null
$keepRunning = $false
try {
    $containerId = (Invoke-Docker (@('run', '--detach', '--rm', '--name', $ContainerName,
        '--publish', "127.0.0.1:${Port}:80", '--entrypoint', 'nginx') + $mounts + @($Image, '-g', 'daemon off;'))).Trim()
    $url = "http://127.0.0.1:$Port/"
    $ready = $false
    for ($attempt = 0; $attempt -lt 30; $attempt++) {
        try {
            $response = Invoke-WebRequest -Uri $url -NoProxy -TimeoutSec 2
            if ($response.StatusCode -eq 200) { $ready = $true; break }
        } catch { Start-Sleep -Milliseconds 200 }
    }
    if (-not $ready) {
        $logs = Invoke-Docker @('logs', '--tail', '30', $containerId)
        throw "Nginx did not become ready at $url`n$logs"
    }
    Write-Host "Website: $url"
    Write-Host "Resume: ${url}#resume"
    Write-Host "Stop: docker stop $ContainerName"
    Write-Host 'Serving the live checkout. Refresh your browser after edits or resume rebuilds.'
    if ($Detached) { $keepRunning = $true }
    else {
        Write-Host 'Following Nginx logs; Ctrl+C stops and removes this container.'
        & $docker logs --follow $containerId
        if ($LASTEXITCODE -ne 0) { throw 'Docker log streaming failed.' }
    }
}
finally {
    if ($containerId -and -not $keepRunning) {
        # Use our returned ID so cleanup never targets a replacement container.
        & $docker stop --time 5 $containerId 2>$null | Out-Null
    }
}
