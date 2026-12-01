# Package metadata is read without executing package code. Build/browser entry
# points are executed only by their explicit callers for a trusted local package.
function Read-ResumePrivatePackage([string] $PackagePath, [switch] $RequireBrowserChecks, [switch] $RequireExport) {
    $package = [IO.Path]::GetFullPath($PackagePath)
    $privateRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../.private-resume'))
    if (-not $package.StartsWith($privateRoot + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Private packages must be installed under .private-resume.'
    }
    for ($ancestor = $package; $ancestor -and $ancestor.Length -ge $privateRoot.Length; $ancestor = Split-Path $ancestor -Parent) {
        if ((Test-Path -LiteralPath $ancestor) -and ((Get-Item -LiteralPath $ancestor -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw 'Private package paths may not traverse symbolic links or junctions.'
        }
    }
    $manifestPath = Join-Path $package 'package.json'
    if (-not (Test-Path -LiteralPath $manifestPath)) { throw 'Private package is not installed. Import its ZIP with Manage-PrivateResumePackage.ps1.' }
    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -AsHashtable
    if ($manifest.version -ne 1 -or $manifest.id -cnotmatch '^[a-z][a-z0-9]*(-[a-z0-9]+)*$') { throw 'Unsupported private package manifest.' }
    foreach ($key in @('entry', 'browserChecks', 'exportEntry')) {
        if (-not $manifest.ContainsKey($key)) {
            if ($key -eq 'entry' -or ($key -eq 'browserChecks' -and $RequireBrowserChecks) -or ($key -eq 'exportEntry' -and $RequireExport)) { throw "Private package must declare '$key'." }
            continue
        }
        if ($manifest[$key] -cnotmatch '^scripts/[A-Za-z0-9.-]+\.ps1$') { throw "Invalid package $key path." }
        $scriptPath = Join-Path $package $manifest[$key]
        foreach ($candidate in @((Join-Path $package 'scripts'), $scriptPath)) {
            if (-not (Test-Path -LiteralPath $candidate) -or ((Get-Item -LiteralPath $candidate -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                throw "Missing or linked package $key path."
            }
        }
    }
    if (($RequireBrowserChecks -or $RequireExport) -and -not $manifest.ContainsKey('exports')) { throw 'Private package must declare PDF and Word exports.' }
    if ($manifest.ContainsKey('exports')) {
        foreach ($extension in @('pdf', 'docx')) {
            if (-not $manifest.exports.ContainsKey($extension) -or $manifest.exports[$extension] -cnotmatch ('^[A-Za-z0-9][A-Za-z0-9_-]*\.' + $extension + '$')) {
                throw "Invalid package $extension export filename; use a filename relative to the export directory."
            }
        }
    }
    return $manifest
}
