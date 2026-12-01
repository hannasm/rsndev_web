#Requires -Version 7.4
[CmdletBinding()]
param(
    [string] $BrowserPath,
    [string] $PrivatePackagePath,
    [switch] $Draft,
    [switch] $RefreshPrivateArchive
)

# Generate and verify locally, then copy only the standard exports to public paths.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $PSScriptRoot 'Resume.PrivatePackage.ps1')
if (($Draft -or $RefreshPrivateArchive) -and -not $PrivatePackagePath) {
    throw '-Draft and -RefreshPrivateArchive require -PrivatePackagePath.'
}
& (Join-Path $PSScriptRoot 'Build-Resume.ps1')
$qa = Join-Path $root '.resume-preview'
$browserOptions = @{}
if ($BrowserPath) { $browserOptions.BrowserPath = $BrowserPath }
if ($PrivatePackagePath) {
    $PrivatePackagePath = [IO.Path]::GetFullPath($PrivatePackagePath)
    $privateManifest = Read-ResumePrivatePackage $PrivatePackagePath -RequireBrowserChecks -RequireExport
    & (Join-Path $PSScriptRoot 'Build-PrivateResume.ps1') -PackagePath $PrivatePackagePath -Draft:$Draft
    $browserOptions.PrivatePackagePath = $PrivatePackagePath
    $qa = Join-Path $PrivatePackagePath 'output/qa'
}
$exportRoot = Join-Path $qa 'exports'
$exportOptions = @{}
if ($BrowserPath) { $exportOptions.BrowserPath = $BrowserPath }
& (Join-Path $PSScriptRoot 'Export-ResumeDocuments.ps1') -HtmlPath (Join-Path $root 'resume-standard.html') -JsonPath (Join-Path $root 'resume-standard.json') -OutputDirectory $exportRoot @exportOptions
$browserOptions.ExportDirectory = $exportRoot
if ($PrivatePackagePath) {
    $privateExportRoot = Join-Path $PrivatePackagePath 'output/exports'
    & (Join-Path $PrivatePackagePath $privateManifest.exportEntry) -RepositoryRoot $root -PackageRoot $PrivatePackagePath -OutputDirectory $privateExportRoot @exportOptions
    $browserOptions.PrivateExportDirectory = $privateExportRoot
}
# Validation consumes staged exports; no test output is used as a deliverable.
& (Join-Path $PSScriptRoot 'Test-ResumeBrowser.ps1') @browserOptions
foreach ($name in @('sean_hanna_resume_full.pdf', 'sean_hanna_resume_full.docx')) {
    Copy-Item -LiteralPath (Join-Path $exportRoot $name) -Destination (Join-Path $root $name) -Force
    Write-Host "Exported $name"
}
if ($PrivatePackagePath) {
    $output = Join-Path $PrivatePackagePath 'output'
    foreach ($extension in @('pdf', 'docx')) {
        Copy-Item -LiteralPath (Join-Path $privateExportRoot $privateManifest.exports[$extension]) -Destination (Join-Path $output "sean_hanna_resume_full.$extension") -Force
    }
    Write-Host "Private exports: $output"
    if ($RefreshPrivateArchive) {
        & (Join-Path $PSScriptRoot 'Manage-PrivateResumePackage.ps1') -Action Export -PackagePath $PrivatePackagePath -IncludeArtifacts -Force
    }
}
