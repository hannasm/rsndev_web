#Requires -Version 7.4
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../.private-resume'))
$fixture = Join-Path $root ('package-test-' + [guid]::NewGuid().ToString('N'))
$source = Join-Path $fixture 'source'
$installed = Join-Path $fixture 'installed'
$zipPath = Join-Path $fixture 'bundle.zip'
$manager = Join-Path $PSScriptRoot 'Manage-PrivateResumePackage.ps1'
. (Join-Path $PSScriptRoot 'Resume.PrivatePackage.ps1')
$defaultArchive = $null
$passed = 0
function Assert-Package([bool] $Value, [string] $Message) { if (-not $Value) { throw "Package check failed: $Message" }; $script:passed++; Write-Host "PASS $Message" }
try {
    $null = New-Item -ItemType Directory -Path (Join-Path $source 'scripts'),(Join-Path $source 'output') -Force
    '{"version":1,"id":"test","entry":"scripts/Build.ps1"}' | Set-Content (Join-Path $source 'package.json')
    'throw "Import must not execute package code"' | Set-Content (Join-Path $source 'scripts/Build.ps1')
    'Generated sample' | Set-Content (Join-Path $source 'output/sample.txt')
    $null = New-Item -ItemType Directory -Path (Join-Path $source 'output/exports/browser-example'),(Join-Path $source 'output/qa') -Force
    'Temporary browser profile' | Set-Content (Join-Path $source 'output/exports/browser-example/cache.txt')
    'Test preview' | Set-Content (Join-Path $source 'output/qa/preview.txt')
    & $manager -Action Export -PackagePath $source -ArchivePath $zipPath 6>$null
    & $manager -Action Import -PackagePath $installed -ArchivePath $zipPath 6>$null
    Assert-Package ((Get-FileHash (Join-Path $source 'scripts/Build.ps1')).Hash -ceq (Get-FileHash (Join-Path $installed 'scripts/Build.ps1')).Hash) 'source ZIP round-trips without executing scripts'
    Assert-Package (-not (Test-Path (Join-Path $installed 'output'))) 'generated artifacts are opt-in for ZIP export'
    & $manager -Action Export -PackagePath $source -ArchivePath $zipPath -IncludeArtifacts -Force 6>$null
    & $manager -Action Import -PackagePath $installed -ArchivePath $zipPath 6>$null
    Assert-Package (Test-Path (Join-Path $installed 'output/sample.txt')) 'explicit artifact export round-trips generated files'
    Assert-Package (-not (Test-Path (Join-Path $installed 'output/exports')) -and -not (Test-Path (Join-Path $installed 'output/qa'))) 'artifact ZIP excludes export staging and browser QA'
    'local edits' | Set-Content (Join-Path $installed 'scripts/Build.ps1')
    $rejected = $false
    try { & $manager -Action Import -PackagePath $installed -ArchivePath $zipPath 6>$null } catch { $rejected = $_.Exception.Message.Contains('Existing package differs') }
    Assert-Package ($rejected -and (Get-Content (Join-Path $installed 'scripts/Build.ps1') -Raw).Trim() -eq 'local edits') 'import preserves conflicting local edits unless replacement is explicit'
    $archive = [IO.Compression.ZipFile]::Open($zipPath,[IO.Compression.ZipArchiveMode]::Update)
    try {
        $archive.GetEntry('output/sample.txt').Delete()
        $writer = [IO.StreamWriter]::new($archive.CreateEntry('output/sample.txt').Open())
        try { $writer.Write('corrupt') } finally { $writer.Dispose() }
    } finally { $archive.Dispose() }
    $rejected = $false
    try { & $manager -Action Import -PackagePath $installed -ArchivePath $zipPath -Force 6>$null } catch { $rejected = $_.Exception.Message.Contains('Hash mismatch') }
    Assert-Package ($rejected -and (Get-Content (Join-Path $installed 'scripts/Build.ps1') -Raw).Trim() -eq 'local edits') 'hash validation happens before installed files are modified'
    $bad = Join-Path $fixture 'traversal.zip'
    $archive = [IO.Compression.ZipFile]::Open($bad,[IO.Compression.ZipArchiveMode]::Create)
    try { $null = $archive.CreateEntry('../escape.txt') } finally { $archive.Dispose() }
    $rejected = $false
    try { & $manager -Action Import -PackagePath $installed -ArchivePath $bad 6>$null } catch { $rejected = $_.Exception.Message.Contains('Unsafe archive entry') }
    Assert-Package ($rejected -and -not (Test-Path (Join-Path $fixture 'escape.txt'))) 'ZIP traversal paths are rejected'
    $rejected = $false
    try { & $manager -Action Export -PackagePath $source -ArchivePath (Join-Path $PSScriptRoot '../public-bundle.zip') 6>$null } catch { $rejected = $_.Exception.Message.Contains('must remain under') }
    Assert-Package $rejected 'private ZIP export cannot write into the public root'

    # A neutral package demonstrates that shared tooling does not assume any
    # installed organization's template, hook names, or artifact names.
    $descriptor = @{
        version = 1; id = ('example-' + [guid]::NewGuid().ToString('N'))
        entry = 'scripts/Build.ps1'; browserChecks = 'scripts/Inspect-Example.ps1'
        exportEntry = 'scripts/Export-Example.ps1'
        exports = @{ pdf = 'custom-document.pdf'; docx = 'custom-document.docx' }
    }
    '# Package-specific browser checks' | Set-Content (Join-Path $source 'scripts/Inspect-Example.ps1')
    '# Package-specific export entry' | Set-Content (Join-Path $source 'scripts/Export-Example.ps1')
    @'
param($RepositoryRoot, $PackageRoot, $DataPath, $OutputDirectory, [switch]$Draft, [switch]$Check)
if (-not $Check) {
    [IO.File]::WriteAllText((Join-Path $OutputDirectory 'build-marker.txt'), 'example-build-entry')
}
'@ | Set-Content (Join-Path $source 'scripts/Build.ps1')
    $descriptor | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $source 'package.json')
    $resolved = Read-ResumePrivatePackage $source -RequireBrowserChecks -RequireExport
    Assert-Package ($resolved.browserChecks -eq 'scripts/Inspect-Example.ps1' -and $resolved.exportEntry -eq 'scripts/Export-Example.ps1' -and $resolved.exports.pdf -eq 'custom-document.pdf') 'package metadata selects separate export and validation entries'
    & (Join-Path $PSScriptRoot 'Build-PrivateResume.ps1') -PackagePath $source
    Assert-Package ((Get-Content (Join-Path $source 'output/build-marker.txt') -Raw) -eq 'example-build-entry') 'generic build dispatches the declared package entry'
    $defaultArchive = Join-Path $root "packages/$($descriptor.id)-resume-private.zip"
    & $manager -Action Export -PackagePath $source 6>$null
    Assert-Package (Test-Path -LiteralPath $defaultArchive) 'default archive name derives from the package ID'

    $descriptor.Remove('exportEntry')
    $descriptor | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $source 'package.json')
    $rejected = $false
    try { $null = Read-ResumePrivatePackage $source -RequireExport } catch { $rejected = $_.Exception.Message.Contains("must declare 'exportEntry'") }
    Assert-Package $rejected 'full export requires a generation entry independent of tests'
    $descriptor.exportEntry = '../Outside.ps1'
    $descriptor | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $source 'package.json')
    $rejected = $false
    try { $null = Read-ResumePrivatePackage $source -RequireExport } catch { $rejected = $_.Exception.Message.Contains('Invalid package exportEntry') }
    Assert-Package $rejected 'package export entry cannot escape the package'
    $descriptor.exportEntry = 'scripts/Export-Example.ps1'
    $descriptor.browserChecks = '../Outside.ps1'
    $descriptor | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $source 'package.json')
    $rejected = $false
    try { $null = Read-ResumePrivatePackage $source -RequireBrowserChecks } catch { $rejected = $_.Exception.Message.Contains('Invalid package browserChecks') }
    Assert-Package $rejected 'package browser entry cannot escape the package'
    $descriptor.browserChecks = 'scripts/Inspect-Example.ps1'
    $descriptor.exports.pdf = '../public.pdf'
    $descriptor | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $source 'package.json')
    $rejected = $false
    try { $null = Read-ResumePrivatePackage $source -RequireBrowserChecks } catch { $rejected = $_.Exception.Message.Contains('Invalid package pdf export') }
    Assert-Package $rejected 'package export filenames cannot escape the export directory'
    Write-Host "$passed private package checks passed."
} finally {
    if ($defaultArchive -and (Test-Path -LiteralPath $defaultArchive)) { Remove-Item -LiteralPath $defaultArchive }
    $resolved = [IO.Path]::GetFullPath($fixture)
    if ($resolved.StartsWith($root + [IO.Path]::DirectorySeparatorChar,[StringComparison]::OrdinalIgnoreCase) -and (Split-Path $resolved -Leaf).StartsWith('package-test-')) { Remove-Item -LiteralPath $resolved -Recurse -Force }
}
