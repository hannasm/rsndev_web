#Requires -Version 7.4
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $HtmlPath,
    [Parameter(Mandatory)] [string] $JsonPath,
    [Parameter(Mandatory)] [string] $OutputDirectory,
    [string] $PdfName = 'sean_hanna_resume_full.pdf',
    [string] $WordName = 'sean_hanna_resume_full.docx',
    [string] $RendererPath,
    [string] $BrowserPath
)

# Generate deliverables independently of the test suite. Callers validate the
# staged files before copying them to their final download locations.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Resume.Browser.ps1')
. (Join-Path $PSScriptRoot 'Resume.ExportData.ps1')
. (Join-Path $PSScriptRoot 'Resume.Paths.ps1')
foreach ($name in @($PdfName, $WordName)) {
    if ($name -cnotmatch '^[A-Za-z0-9][A-Za-z0-9_-]*\.(pdf|docx)$') { throw 'Export names must be plain PDF or DOCX filenames.' }
}
foreach ($path in @($HtmlPath, $JsonPath) + $(if ($RendererPath) { @($RendererPath) } else { @() })) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing export input: $path" }
}
$output = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory)
$HtmlPath = (Resolve-Path -LiteralPath $HtmlPath).Path
$JsonPath = (Resolve-Path -LiteralPath $JsonPath).Path
if (-not (Test-PrivateResumePath $output)) {
    foreach ($inputPath in @($HtmlPath, $JsonPath, $RendererPath)) {
        if ($inputPath -and (Test-PrivateResumePath $inputPath)) {
            throw 'Choose an output directory under .private-resume for private inputs.'
        }
    }
}
Start-ResumeBrowser $BrowserPath $output
try {
    $null = Send-DevTools 'Emulation.setDeviceMetricsOverride' @{ width = 816; height = 1056; deviceScaleFactor = 1; mobile = $false }
    $uri = [uri]::new([IO.Path]::GetFullPath($HtmlPath))
    $null = Send-DevTools 'Page.navigate' @{ url = $uri.AbsoluteUri }
    $ready = $false
    for ($attempt = 0; $attempt -lt 100; $attempt++) {
        if (Invoke-BrowserExpression 'document.readyState === "complete" && !!document.querySelector(".resume-export-data")') { $ready = $true; break }
        Start-Sleep -Milliseconds 100
    }
    if (-not $ready) { throw "Resume did not load: $HtmlPath" }
    $null = Invoke-BrowserExpression 'document.fonts.ready.then(() => true)'
    $null = Send-DevTools 'Emulation.setEmulatedMedia' @{ media = 'print' }
    $pdf = Send-DevTools 'Page.printToPDF' @{ preferCSSPageSize = $true; printBackground = $true; displayHeaderFooter = $false }
    [IO.File]::WriteAllBytes((Join-Path $output $PdfName), (Add-ResumePdfData $pdf.data $JsonPath))
    Export-ResumeWord $JsonPath (Join-Path $output $WordName) $RendererPath
    Write-Host "Generated PDF and Word documents in $output."
}
finally { Stop-ResumeBrowser }
