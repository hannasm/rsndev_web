#Requires -Version 7.4
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $PackagePath,
    [string] $DataPath = (Join-Path $PSScriptRoot '../data/resume.json'),
    [switch] $Draft,
    [switch] $Check
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $PSScriptRoot 'Resume.PrivatePackage.ps1')
$package = [IO.Path]::GetFullPath($PackagePath)
$manifest = Read-ResumePrivatePackage $package
# Running a build executes package code. Import only your trusted private bundle.
& (Join-Path $package $manifest.entry) -RepositoryRoot $root -PackageRoot $package -DataPath $DataPath -OutputDirectory (Join-Path $package 'output') -Draft:$Draft -Check:$Check
