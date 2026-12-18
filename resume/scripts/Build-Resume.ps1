#Requires -Version 7.4
[CmdletBinding()]
param(
    [string] $DataPath,
    [string] $ProfilePath = (Join-Path $PSScriptRoot '../data/profiles/standard.json'),
    [string] $OutputDirectory = (Split-Path $PSScriptRoot -Parent),
    [switch] $Check
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $PSScriptRoot 'Resume.Paths.ps1')
$DataPath = Resolve-ResumeDataPath $DataPath $ProfilePath
$OutputDirectory = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory)
if (((Test-PrivateResumePath $ProfilePath) -or (Test-PrivateResumePath $DataPath)) -and
    -not (Test-PrivateResumePath $OutputDirectory)) {
    throw 'Choose an output directory under .private-resume for private inputs.'
}
. (Join-Path $PSScriptRoot 'Resume.Rendering.ps1')
$isDefaultOutput = $OutputDirectory.TrimEnd([IO.Path]::DirectorySeparatorChar) -eq [IO.Path]::GetFullPath($root).TrimEnd([IO.Path]::DirectorySeparatorChar)
$null = & (Join-Path $PSScriptRoot 'Test-Resume.ps1') -DataPath $DataPath -ProfilePath $ProfilePath -PublicSource:$isDefaultOutput -ForPublication -PassThru
$data = Get-Content -LiteralPath $DataPath -Raw | ConvertFrom-Json -AsHashtable -Depth 100
$profile = Get-Content -LiteralPath $ProfilePath -Raw | ConvertFrom-Json -AsHashtable -Depth 100
if ($profile.template -ne 'standard') { throw 'Use Build-PrivateResume.ps1 for a private template package.' }
$document = Resolve-ResumeDocument $data $profile
$templateRoot = Join-Path $root 'templates'
$template = Get-Content -LiteralPath (Join-Path $templateRoot 'standard.html') -Raw
$jsonLd = ConvertTo-ResumeJsonLd $document | ConvertTo-Json -Depth 100 -EscapeHandling EscapeHtml
$payload = $document | ConvertTo-Json -Depth 100 -EscapeHandling EscapeHtml
$person = $document.person
$links = @(
    "<li>$(ConvertTo-ResumeHtmlText $person.location)</li>"
    "<li><a href=`"mailto:$(ConvertTo-ResumeHtmlText $person.email)`">$(ConvertTo-ResumeHtmlText $person.email)</a></li>"
    "<li><a href=`"tel:$(ConvertTo-ResumeHtmlText ($person.telephone -replace '[ -]', ''))`">$(ConvertTo-ResumeHtmlText $person.telephone)</a></li>"
    "<li><a href=`"$(ConvertTo-ResumeHtmlText $person.website)`">$(ConvertTo-ResumeHtmlText ($person.website -replace '^https://', '' -replace '/$', ''))</a></li>"
)
foreach ($link in $person.links) {
    $links += "<li><a href=`"$(ConvertTo-ResumeHtmlText $link.url)`">$(ConvertTo-ResumeHtmlText ($link.url -replace '^https://', '' -replace '/$', ''))</a></li>"
}
$navigation = @()
foreach ($section in $document.sections) {
    if ($section.id -in @('employment', 'education')) {
        $navigation += "<a href=`"#section-$($section.id)`">$(ConvertTo-ResumeHtmlText $section.title)</a>"
    }
}
$invariant = [cultureinfo]::InvariantCulture
# CSS font names are deliberately constrained; arbitrary CSS from JSON is not
# interpolated. Other content remains plain text and is HTML-escaped.
if ($document.presentation.fontFamily -cnotmatch '^[A-Za-z][A-Za-z0-9 -]*$') { throw 'fontFamily must be a plain font name.' }
$font = $document.presentation.fontFamily
$fontSize = $document.presentation.fontSizePt.ToString($invariant)
$margin = $document.presentation.marginInches.ToString($invariant)
$presentationCss = ":root { --resume-font: '$font', Arial, sans-serif; --resume-print-size: ${fontSize}pt; }`n@page { size: letter; margin: ${margin}in; }"
$tokens = @{
    NAME = (ConvertTo-ResumeHtmlText $person.name)
    HEADLINE = (ConvertTo-ResumeHtmlText $person.headline)
    WEBSITE = (ConvertTo-ResumeHtmlText $person.website)
    CANONICAL = (ConvertTo-ResumeHtmlText (([uri]$person.website).GetLeftPart([UriPartial]::Authority) + $(if ($profile.id -eq 'standard') { '/resume' } else { "/resume-$($profile.id).html" })))
    LOCATION = (ConvertTo-ResumeHtmlText $person.location)
    EMAIL = (ConvertTo-ResumeHtmlText $person.email)
    PAYLOAD = $payload
    CONTACT = ($links -join "`n")
    NAVIGATION = ($navigation -join "`n")
    SECTIONS = (ConvertTo-ResumeSectionsHtml $document)
    JSONLD = $jsonLd
    PRESENTATION = $presentationCss
}
# One pass prevents content resembling {{TOKEN}} from becoming executable syntax.
function Expand-ResumeTemplate([string] $Source) {
return [regex]::Replace($Source, '\{\{([A-Z]+)\}\}', [System.Text.RegularExpressions.MatchEvaluator]{
    param($match)
    $key = $match.Groups[1].Value
    if (-not $tokens.ContainsKey($key)) { throw "Unknown template token '$key'." }
    return $tokens[$key]
})
}
$html = Expand-ResumeTemplate $template
$outputs = [ordered]@{
    "resume-$($profile.id).html" = $html
    "resume-$($profile.id).json" = $payload
    'resume-standard.css' = (Get-Content -LiteralPath (Join-Path $templateRoot 'standard.css') -Raw)
    'resume-print.css' = (Get-Content -LiteralPath (Join-Path $templateRoot 'print.css') -Raw)
}
if ($profile.id -eq 'standard') {
    $outputs['resume.html'] = $html
    $cover = Expand-ResumeTemplate (Get-Content -LiteralPath (Join-Path $templateRoot 'cover.html') -Raw)
    $outputs['cover.html'] = $cover
    $coverBody = [regex]::Match($cover, '(?s)<body[^>]*>(.*?)</body>').Groups[1].Value.Replace('class="cover page"', 'class="cover page resume-cover"')
    $outputs['resume-cover.html'] = $html.Replace('<main class="resume-sheet"', $coverBody + "`n" + '<main class="resume-sheet"')
}
$out = [System.IO.Path]::GetFullPath($OutputDirectory)
if ($isDefaultOutput -and $profile.id -eq 'standard') {
    # Keep the public entry document at the website root. Its companion assets
    # live beside the generated alias under resume/.
    $outputs.Remove('resume.html')
    $outputs['../resume.html'] = $html.Replace('href="resume-standard.css"', 'href="resume/resume-standard.css"').Replace('href="resume-print.css"', 'href="resume/resume-print.css"').Replace('src="resume-downloads.js"', 'src="resume/resume-downloads.js"').Replace('href="sean_hanna_resume_full.pdf"', 'href="resume/sean_hanna_resume_full.pdf"').Replace('href="sean_hanna_resume_full.docx"', 'href="resume/sean_hanna_resume_full.docx"')
}
if (-not $Check -and -not (Test-Path -LiteralPath $out)) { $null = New-Item -ItemType Directory -Path $out }
$stale = @()
foreach ($entry in $outputs.GetEnumerator()) {
    # Deterministic LF/UTF-8 output, independent of workstation newline settings.
    $content = ($entry.Value -replace "`r`n", "`n").TrimEnd() + "`n"
    $path = Join-Path $out $entry.Key
    if ($Check) {
        if (-not (Test-Path -LiteralPath $path) -or [System.IO.File]::ReadAllText($path) -cne $content) { $stale += $entry.Key }
    }
    else { [System.IO.File]::WriteAllText($path, $content, [System.Text.UTF8Encoding]::new($false)) }
}
if ($stale.Count) { throw "Generated resume artifacts are missing or stale: $($stale -join ', '). Run resume/scripts/Build-Resume.ps1." }
# Alternate output folders need the authored export script and pinned vendor
# assets too. Preserve vendor bytes; do not normalize or rewrite upstream code.
if (-not $isDefaultOutput) {
    foreach ($asset in @('resume-downloads.js')) {
        $source = Join-Path $root $asset
        $destination = Join-Path $out $asset
        if ($Check) {
            if (-not (Test-Path -LiteralPath $destination) -or (Get-FileHash -LiteralPath $source).Hash -cne (Get-FileHash -LiteralPath $destination).Hash) { throw "Missing or stale runtime asset: $asset" }
        }
        else {
            $null = New-Item -ItemType Directory -Path (Split-Path $destination -Parent) -Force
            Copy-Item -LiteralPath $source -Destination $destination
        }
    }
}
if ($Check) { Write-Host 'Generated resume artifacts are current.' }
else { Write-Host "Generated $($outputs.Count) static artifacts in $out." }
