#Requires -Version 7.4
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $PackagePath,
    [string] $DataPath,
    [switch] $Draft,
    [switch] $Check
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $PSScriptRoot 'Resume.PrivatePackage.ps1')
. (Join-Path $PSScriptRoot 'Resume.Paths.ps1')
$package = (Resolve-Path -LiteralPath $PackagePath).Path
if (-not $DataPath) {
    $DataPath = Join-Path $root '.private-resume/data/resume.json'
    if (-not (Test-PrivateResumePath $package) -or -not (Test-Path -LiteralPath $DataPath)) {
        $DataPath = Join-Path $root 'data/resume.json'
    }
}
if ((Test-PrivateResumePath $DataPath) -and -not (Test-PrivateResumePath $package)) {
    throw 'Install the package under .private-resume before using private data.'
}
$manifest = Read-ResumePrivatePackage $package
# Running a build executes package code. Import only your trusted private bundle.
& (Join-Path $package $manifest.entry) -RepositoryRoot $root -PackageRoot $package -DataPath $DataPath -OutputDirectory (Join-Path $package 'output') -Draft:$Draft -Check:$Check
