#Requires -Version 7.4
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Export','Import')][string] $Action,
    [Parameter(Mandatory)][string] $PackagePath,
    [string] $ArchivePath,
    [switch] $IncludeArtifacts,
    [switch] $Force
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Resume.PrivatePackage.ps1')
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../.private-resume'))
$prefix = $root + [IO.Path]::DirectorySeparatorChar
function Assert-PrivatePath([string] $Path) {
    $full = [IO.Path]::GetFullPath($Path)
    if (-not $full.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)) { throw 'Package and exported ZIP paths must remain under .private-resume.' }
    for ($ancestor = $full; $ancestor -and $ancestor.Length -ge $root.Length; $ancestor = Split-Path $ancestor -Parent) {
        if (Test-Path -LiteralPath $ancestor) {
            if ((Get-Item -LiteralPath $ancestor -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Private package paths may not traverse symbolic links or junctions.' }
        }
    }
    return $full
}
function Get-SafeRelativePath([string] $Name) {
    if (-not $Name -or $Name -match '[\\:\x00<>"|?*]' -or $Name.StartsWith('/') -or @($Name.Split('/') | Where-Object { $_ -in @('','..','.') -or $_ -match '[. ]$|^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\.|$)' }).Count) { throw "Unsafe archive entry path: $Name" }
    return $Name
}
$package = Assert-PrivatePath $PackagePath
if ($Action -eq 'Export') {
    $descriptor = Read-ResumePrivatePackage $package
    if (-not $ArchivePath) { $ArchivePath = Join-Path $root "packages/$($descriptor.id)-resume-private.zip" }
} elseif (-not $ArchivePath) { throw '-ArchivePath is required for Import.' }
$archivePathFull = [IO.Path]::GetFullPath($ArchivePath)
$stage = Assert-PrivatePath (Join-Path $root ('.transfer-' + [guid]::NewGuid().ToString('N')))
$null = New-Item -ItemType Directory -Path $stage -Force
try {
    if ($Action -eq 'Export') {
        $archivePathFull = Assert-PrivatePath $archivePathFull
        if ($archivePathFull.StartsWith($package + [IO.Path]::DirectorySeparatorChar,[StringComparison]::OrdinalIgnoreCase)) { throw 'Store the ZIP outside the package directory.' }
        if ((Test-Path -LiteralPath $archivePathFull) -and -not $Force) { throw 'Archive already exists. Use -Force to replace this ZIP.' }
        if (-not (Test-Path -LiteralPath (Join-Path $package 'package.json'))) { throw 'Missing package.json.' }
        $files = @(Get-ChildItem -LiteralPath $package -Recurse -File -Force | Sort-Object FullName)
        $entries = @()
        foreach ($file in $files) {
            $null = Assert-PrivatePath $file.FullName
            $relative = Get-SafeRelativePath ([IO.Path]::GetRelativePath($package,$file.FullName).Replace('\','/'))
            if (-not $IncludeArtifacts -and $relative.StartsWith('output/')) { continue }
            # Browser QA includes disposable profiles/logs, not portable deliverables.
            if ($relative.StartsWith('output/qa/') -or $relative.StartsWith('output/exports/')) { continue }
            if ($relative -eq 'bundle-manifest.json') { continue }
            $entries += [ordered]@{ path = $relative; sha256 = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash }
        }
        $tempZip = Join-Path $stage 'package.zip'
        $zip = [IO.Compression.ZipFile]::Open($tempZip,[IO.Compression.ZipArchiveMode]::Create)
        try {
            foreach ($entry in $entries) { $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip,(Join-Path $package $entry.path),$entry.path,[IO.Compression.CompressionLevel]::Optimal) }
            $manifest = $zip.CreateEntry('bundle-manifest.json')
            $writer = [IO.StreamWriter]::new($manifest.Open(),[Text.UTF8Encoding]::new($false))
            try { $writer.Write((@{ version = 1; files = $entries; includesArtifacts = [bool]$IncludeArtifacts } | ConvertTo-Json -Depth 10)) } finally { $writer.Dispose() }
        } finally { $zip.Dispose() }
        $null = New-Item -ItemType Directory -Path (Split-Path $archivePathFull -Parent) -Force
        Copy-Item -LiteralPath $tempZip -Destination $archivePathFull -Force
        Write-Host "Exported $($entries.Count) private files to $archivePathFull. ZIP is not encrypted."
    } else {
        $zip = [IO.Compression.ZipFile]::OpenRead($archivePathFull)
        try {
            $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            [long]$total = 0
            foreach ($entry in $zip.Entries) {
                $null = Get-SafeRelativePath $entry.FullName
                if (-not $seen.Add($entry.FullName)) { throw 'Duplicate archive path.' }
                if ((($entry.ExternalAttributes -shr 16) -band 0xF000) -eq 0xA000) { throw 'Archive symbolic links are not supported.' }
                $total += $entry.Length
                if ($total -gt 134217728 -or $seen.Count -gt 5000) { throw 'Private archive exceeds import limits.' }
            }
            $entry = $zip.GetEntry('bundle-manifest.json')
            if (-not $entry) { throw 'Missing bundle manifest.' }
            $reader = [IO.StreamReader]::new($entry.Open())
            try { $manifest = $reader.ReadToEnd() | ConvertFrom-Json } finally { $reader.Dispose() }
            if ($manifest.version -ne 1 -or $manifest.files.Count -ne $seen.Count - 1) { throw 'Invalid bundle manifest.' }
            $listed = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            foreach ($file in $manifest.files) {
                $relative = Get-SafeRelativePath $file.path
                if (-not $listed.Add($relative) -or $file.sha256 -notmatch '^[A-Fa-f0-9]{64}$') { throw 'Invalid manifest entry.' }
                $entry = $zip.GetEntry($relative)
                if (-not $entry) { throw 'Manifest references a missing file.' }
                $destination = Assert-PrivatePath (Join-Path $stage $relative)
                $null = New-Item -ItemType Directory -Path (Split-Path $destination -Parent) -Force
                [IO.Compression.ZipFileExtensions]::ExtractToFile($entry,$destination)
                if ((Get-FileHash -LiteralPath $destination).Hash -ine $file.sha256) { throw "Hash mismatch for $relative." }
            }
        } finally { $zip.Dispose() }
        $descriptorPath = Join-Path $stage 'package.json'
        if (-not (Test-Path -LiteralPath $descriptorPath)) { throw 'Missing package descriptor.' }
        $descriptor = Get-Content -LiteralPath $descriptorPath -Raw | ConvertFrom-Json
        if ($descriptor.version -ne 1 -or $descriptor.entry -notmatch '^scripts/[A-Za-z0-9.-]+\.ps1$' -or -not $listed.Contains($descriptor.entry)) { throw 'Invalid package descriptor.' }
        $null = Read-ResumePrivatePackage $stage
        # Validate every destination before changing any installed package files.
        foreach ($file in $manifest.files) {
            $destination = Assert-PrivatePath (Join-Path $package $file.path)
            if (Test-Path -LiteralPath $destination) {
                if (-not $Force -and (Get-FileHash -LiteralPath $destination).Hash -ine $file.sha256) { throw "Existing package differs at $($file.path). Use -Force to replace files." }
            }
        }
        foreach ($file in $manifest.files) {
            $destination = Join-Path $package $file.path
            $null = New-Item -ItemType Directory -Path (Split-Path $destination -Parent) -Force
            Copy-Item -LiteralPath (Join-Path $stage $file.path) -Destination $destination -Force
        }
        Write-Host "Imported verified files into $package. No package scripts were executed."
    }
} finally {
    $resolved = Assert-PrivatePath $stage
    if ((Split-Path $resolved -Leaf).StartsWith('.transfer-')) { Remove-Item -LiteralPath $resolved -Recurse -Force }
}
