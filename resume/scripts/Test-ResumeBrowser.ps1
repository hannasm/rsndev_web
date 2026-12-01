#Requires -Version 7.4
[CmdletBinding()]
param(
    [string] $BrowserPath,
    [string] $HtmlPath = (Join-Path $PSScriptRoot '../resume-standard.html'),
    [string] $ArtifactDirectory = (Join-Path $PSScriptRoot '../.resume-preview'),
    [string] $ExportDirectory = (Join-Path $PSScriptRoot '..'),
    [string] $PrivateExportDirectory,
    [string] $PrivatePackagePath
)

# Validate existing exports and browser behavior using local Chromium.
# Test-only print previews and fixtures stay in the ignored QA directory.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Resume.Browser.ps1')
. (Join-Path $PSScriptRoot 'Resume.ExportData.ps1')
. (Join-Path $PSScriptRoot 'Resume.ExportChecks.ps1')
. (Join-Path $PSScriptRoot 'Resume.PrivatePackage.ps1')
$standardJsonPath = Join-Path (Split-Path $HtmlPath -Parent) 'resume-standard.json'
if ($PrivatePackagePath) {
    $PrivatePackagePath = [IO.Path]::GetFullPath($PrivatePackagePath)
    $privateManifest = Read-ResumePrivatePackage $PrivatePackagePath -RequireBrowserChecks
    $ArtifactDirectory = Join-Path $PrivatePackagePath 'output/qa'
    if (-not $PrivateExportDirectory) { $PrivateExportDirectory = Join-Path $PrivatePackagePath 'output/exports' }
}
$exportRoot = [IO.Path]::GetFullPath($ExportDirectory)
foreach ($name in @('sean_hanna_resume_full.pdf', 'sean_hanna_resume_full.docx')) {
    if (-not (Test-Path -LiteralPath (Join-Path $exportRoot $name))) { throw "Missing export $name. Run Build-ResumeExports.ps1 before browser validation." }
}
$artifactRoot = [IO.Path]::GetFullPath($ArtifactDirectory)
$null = New-Item -ItemType Directory -Path $artifactRoot -Force
$preview = $null
Start-ResumeBrowser $BrowserPath $artifactRoot

function Assert-Browser([bool] $Condition, [string] $Message) {
    if (-not $Condition) { throw "Browser check failed: $Message" }
    Write-Host "PASS $Message"
}

try {
    $null = Send-DevTools 'Emulation.setDeviceMetricsOverride' @{ width = 1280; height = 1200; deviceScaleFactor = 1; mobile = $false }
    $null = Send-DevTools 'Emulation.setScriptExecutionDisabled' @{ value = $true }
    $uri = [uri]::new([IO.Path]::GetFullPath($HtmlPath))
    $null = Send-DevTools 'Page.navigate' @{ url = $uri.AbsoluteUri }
    for ($attempt = 0; $attempt -lt 50; $attempt++) {
        if ((Invoke-BrowserExpression 'document.readyState') -eq 'complete') { break }
        Start-Sleep -Milliseconds 100
    }
    $result = Invoke-BrowserExpression @'
(() => {
  const ids = [...document.querySelectorAll('[id]')].map(e => e.id);
  const missingLinks = [...document.querySelectorAll('a[href^="#"]')].filter(a => !document.getElementById(a.hash.slice(1))).length;
  const data = JSON.parse(document.getElementById('structuredResume').textContent);
  return { name: document.querySelector('h1').textContent, skills: document.querySelectorAll('.resume-skill').length,
    duplicateIds: ids.length - new Set(ids).size, missingLinks, structuredName: data['@graph'][0].name,
    overflow: document.documentElement.scrollWidth > innerWidth,
    bodySize: parseFloat(getComputedStyle(document.body).fontSize),
    exportHidden: document.querySelector('.resume-download-docx').hidden };
})()
'@
    Assert-Browser ($result.name -eq 'Sean Hanna' -and $result.skills -gt 0 -and -not $result.exportHidden) 'static resume and downloads readable with page JavaScript disabled'
    Assert-Browser (Invoke-BrowserExpression '!!document.querySelector("a.resume-download-docx[href=\"sean_hanna_resume_full.docx\"][download=\"sean_hanna_resume_full.docx\"]")') 'static Word download is available without page JavaScript'
    Assert-Browser (Invoke-BrowserExpression '!!document.querySelector("a.resume-download-pdf[href=\"sean_hanna_resume_full.pdf\"][download=\"sean_hanna_resume_full.pdf\"]")') 'static PDF download is available without page JavaScript'
    Assert-Browser ($result.duplicateIds -eq 0 -and $result.missingLinks -eq 0) 'unique IDs and valid internal navigation'
    Assert-Browser ($result.structuredName -eq $result.name) 'JSON-LD parses and matches visible identity'
    Assert-Browser (-not $result.overflow -and $result.bodySize -ge 16) 'desktop layout and body text size'
    $shot = Send-DevTools 'Page.captureScreenshot' @{ format = 'png'; captureBeyondViewport = $false }
    [IO.File]::WriteAllBytes((Join-Path $artifactRoot 'desktop.png'), [Convert]::FromBase64String($shot.data))

    $null = Invoke-BrowserExpression "document.getElementById('filter-all').focus(); true"
    $null = Send-DevTools 'Input.dispatchKeyEvent' @{ type = 'keyDown'; key = 'ArrowRight'; code = 'ArrowRight'; windowsVirtualKeyCode = 39 }
    $null = Send-DevTools 'Input.dispatchKeyEvent' @{ type = 'keyUp'; key = 'ArrowRight'; code = 'ArrowRight'; windowsVirtualKeyCode = 39 }
    $filterResult = Invoke-BrowserExpression @'
(() => ({ checked: document.getElementById('filter-development').checked,
  visible: [...document.querySelectorAll('.resume-skill')].filter(e => getComputedStyle(e).display !== 'none').length,
  focused: document.activeElement.id }))()
'@
    Assert-Browser ($filterResult.checked -and $filterResult.visible -gt 0 -and $filterResult.visible -lt $result.skills -and $filterResult.focused -eq 'filter-development') 'radio filtering works with keyboard and no page JavaScript'
    $null = Invoke-BrowserExpression "document.getElementById('filter-all').checked = true; window.scrollTo(0, 0); true"
    foreach ($width in @(390, 320)) {
        $null = Send-DevTools 'Emulation.setDeviceMetricsOverride' @{ width = $width; height = 844; deviceScaleFactor = 1; mobile = $false }
        $overflow = Invoke-BrowserExpression 'document.documentElement.scrollWidth > innerWidth'
        Assert-Browser (-not $overflow) "no horizontal overflow at ${width}px"
        $shot = Send-DevTools 'Page.captureScreenshot' @{ format = 'png'; captureBeyondViewport = $false }
        [IO.File]::WriteAllBytes((Join-Path $artifactRoot "mobile-$width.png"), [Convert]::FromBase64String($shot.data))
    }
    $null = Send-DevTools 'Emulation.setDeviceMetricsOverride' @{ width = 816; height = 1056; deviceScaleFactor = 1; mobile = $false }
    $null = Invoke-BrowserExpression "document.getElementById('filter-leadership').checked = true; true"
    $null = Send-DevTools 'Emulation.setEmulatedMedia' @{ media = 'print' }
    $printResult = Invoke-BrowserExpression @'
(() => ({ visible: [...document.querySelectorAll('.resume-skill')].filter(e => getComputedStyle(e).display !== 'none').length,
  toolbar: getComputedStyle(document.querySelector('.resume-toolbar')).display,
  jsonLd: getComputedStyle(document.getElementById('structuredResume')).display }))()
'@
    Assert-Browser ($printResult.visible -eq $result.skills -and $printResult.toolbar -eq 'none' -and $printResult.jsonLd -eq 'none') 'print includes all selected skills and hides controls and JSON-LD'
    $pdf = Send-DevTools 'Page.printToPDF' @{ preferCSSPageSize = $true; printBackground = $true; displayHeaderFooter = $false }
    # The no-JavaScript print is complete; PDF serialization needs async tasks.
    $null = Send-DevTools 'Emulation.setScriptExecutionDisabled' @{ value = $false }
    $pdfBytes = [Convert]::FromBase64String($pdf.data)
    [IO.File]::WriteAllBytes((Join-Path $artifactRoot 'standalone-print-preview.pdf'), $pdfBytes)
    $pdfText = [Text.Encoding]::ASCII.GetString($pdfBytes)
    $pages = [regex]::Matches($pdfText, '/Type\s*/Page\b').Count
    Assert-Browser ($pdfText -match '/MediaBox\s*\[\s*0\s+0\s+612\s+792\s*\]') 'PDF uses US Letter pages'
    Assert-Browser ($pages -eq 2) 'standard draft prints to two pages'
    $exportPages = Assert-ResumePdfData (Join-Path $exportRoot 'sean_hanna_resume_full.pdf') $standardJsonPath
    Assert-Browser ($exportPages -eq 2) 'generated PDF has two pages'
    $attachmentFixture = Invoke-BrowserExpression @'
(async () => {
  const json = JSON.stringify({version:1, template:'example', profile:'fixture', text:'Résumé 中 <>& " ]]></script>\n'});
  const pdf = await PDFLib.PDFDocument.create(); pdf.addPage();
  const raw = await pdf.saveAsBase64();
  const attached = await ResumePdf.attach(raw, json);
  const restored = await ResumePdf.inspect(attached);
  let duplicateRejected = false, canonicalRejected = false;
  try { await ResumePdf.attach(attached, json); } catch { duplicateRejected = true; }
  try { await ResumePdf.attach(raw, '{"schemaVersion":1,"sources":[]}'); } catch { canonicalRejected = true; }
  return {roundTrip:restored.json === json, duplicateRejected, canonicalRejected};
})()
'@
    Assert-Browser ($attachmentFixture.roundTrip -and $attachmentFixture.duplicateRejected -and $attachmentFixture.canonicalRejected) 'PDF preserves Unicode and markup and rejects duplicate attachments or canonical data'

    # Inspect the generated Word file without regenerating the deliverable.
    $null = Send-DevTools 'Emulation.setEmulatedMedia' @{ media = 'screen' }
    $null = Send-DevTools 'Emulation.setScriptExecutionDisabled' @{ value = $false }
    $null = Send-DevTools 'Page.reload'
    for ($attempt = 0; $attempt -lt 50; $attempt++) {
        if (Invoke-BrowserExpression '!!window.ResumeDownloads') { break }
        Start-Sleep -Milliseconds 100
    }
    Assert-Browser (Invoke-BrowserExpression '!!window.ResumeDownloads && !window.ResumeDocx && !window.docx') 'standalone resume does not load the Word renderer or library'
    Assert-Browser (Invoke-BrowserExpression 'ResumeDownloads.downloadName("pdf", new Date("2026-12-01T16:32:40.999Z")) === "sean_hanna_resume_full_20261201T163240Z.pdf"') 'download timestamp uses filesystem-safe ISO 8601 basic UTC format'
    $null = Send-DevTools 'Browser.setDownloadBehavior' @{ behavior = 'allow'; downloadPath = $artifactRoot }
    $docxPath = Join-Path $exportRoot 'sean_hanna_resume_full.docx'
    $null = Invoke-BrowserExpression "document.getElementById('filter-leadership').checked = true; true"
    $archive = [IO.Compression.ZipFile]::OpenRead($docxPath)
    try {
        $xmlParts = @{}
        foreach ($entry in $archive.Entries) {
            if ($entry.FullName -match '\.xml$|\.rels$') {
                $reader = [IO.StreamReader]::new($entry.Open())
                try { $xmlParts[$entry.FullName] = $reader.ReadToEnd() } finally { $reader.Dispose() }
                $null = [xml]$xmlParts[$entry.FullName]
            }
        }
        Assert-Browser ($xmlParts.ContainsKey('[Content_Types].xml') -and $xmlParts.ContainsKey('word/document.xml') -and $xmlParts.ContainsKey('word/numbering.xml')) 'DOCX contains valid native OOXML document and numbering parts'
        Assert-ResumeWordData $xmlParts $standardJsonPath
        [xml]$wordDocument = $xmlParts['word/document.xml']
        $ns = [Xml.XmlNamespaceManager]::new($wordDocument.NameTable)
        $ns.AddNamespace('w', 'http://schemas.openxmlformats.org/wordprocessingml/2006/main')
        $wordText = @($wordDocument.SelectNodes('//w:t', $ns) | ForEach-Object InnerText) -join ''
        $model = Get-Content -LiteralPath (Join-Path (Split-Path $HtmlPath -Parent) 'resume-standard.json') -Raw | ConvertFrom-Json -AsHashtable -Depth 100
        $expectedText = [Collections.Generic.List[string]]::new()
        foreach ($section in $model.sections) {
            $expectedText.Add($section.title)
            if ($section.Contains('text')) { $expectedText.Add($section.text) }
            foreach ($item in $section.items) {
                foreach ($field in @('name', 'heading', 'subtitle', 'summary', 'description', 'dateLabel', 'technicalScope', 'text')) { if ($item.Contains($field)) { $expectedText.Add($item[$field]) } }
                foreach ($field in @('responsibilities', 'notes')) { if ($item.Contains($field)) { foreach ($value in $item[$field]) { $expectedText.Add($value) } } }
                if ($item.Contains('accomplishments')) { foreach ($value in $item.accomplishments) { $expectedText.Add($value.text) } }
            }
        }
        $missing = @($expectedText | Where-Object { -not $wordText.Contains($_) })
        Assert-Browser ($missing.Count -eq 0) 'DOCX includes all selected content regardless of the screen filter'
        Assert-Browser ($xmlParts['word/document.xml'] -notmatch 'altChunk' -and $wordDocument.SelectNodes('//w:numPr', $ns).Count -gt 0) 'Word export uses native paragraphs and bullet lists, not embedded HTML'
        Assert-Browser (($xmlParts.Keys -match '^word/header').Count -gt 0 -and ($xmlParts.Keys -match '^word/footer').Count -gt 0) 'Word document has native header and footer'
        $footer = ($xmlParts.GetEnumerator() | Where-Object Key -match '^word/footer.*\.xml$' | ForEach-Object Value) -join ''
        Assert-Browser ($footer -match 'PAGE' -and $footer -match 'NUMPAGES') 'Word footer contains page-number fields'
        $size = $wordDocument.SelectSingleNode('//w:pgSz', $ns)
        Assert-Browser ($size.GetAttribute('w', $ns.LookupNamespace('w')) -eq '12240' -and $size.GetAttribute('h', $ns.LookupNamespace('w')) -eq '15840') 'Word page size is US Letter'
    }
    finally { $archive.Dispose() }

    # A synthetic escaping fixture exercises the renderer in memory only.
    Initialize-ResumeWord
    $wordFixture = Invoke-BrowserExpression @'
(async () => {
  const model = JSON.parse(document.querySelector('.resume-export-data').textContent);
  model.person.name = 'Résumé 中 <>& " ]]></script>\n';
  const blob = await ResumeDocx.createBlob(model);
  const data = await new Promise((resolve, reject) => {
    const reader = new FileReader(); reader.onload = () => resolve(reader.result.split(',')[1]);
    reader.onerror = () => reject(reader.error); reader.readAsDataURL(blob);
  });
  return {json:JSON.stringify(model), data};
})()
'@
    $fixtureStream = [IO.MemoryStream]::new([Convert]::FromBase64String($wordFixture.data))
    $fixtureZip = [IO.Compression.ZipArchive]::new($fixtureStream, [IO.Compression.ZipArchiveMode]::Read)
    try {
        $reader = [IO.StreamReader]::new($fixtureZip.GetEntry('customXml/resume-data.xml').Open())
        try { [xml]$fixtureXml = $reader.ReadToEnd() } finally { $reader.Dispose() }
        Assert-Browser ($fixtureXml.DocumentElement.InnerText -ceq $wordFixture.json) 'Word JSON preserves Unicode, quotes, markup, and line breaks through XML escaping'
    } finally { $fixtureZip.Dispose(); $fixtureStream.Dispose() }

    # Exercise the existing hash routes over loopback HTTP, including the old
    # cover-letter views and the extensionless public URL.
    $readyFile = Join-Path $artifactRoot 'preview-url.txt'
    if (Test-Path -LiteralPath $readyFile) { Remove-Item -LiteralPath $readyFile }
    $pwsh = (Get-Process -Id $PID).Path
    $serverScript = Join-Path $PSScriptRoot '../../scripts/Start-ResumePreview.ps1'
    $preview = Start-Process -FilePath $pwsh -ArgumentList @('-NoProfile', '-File', "`"$serverScript`"", '-Port', '0', '-ReadyFile', "`"$readyFile`"") -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $artifactRoot 'preview.log') -RedirectStandardError (Join-Path $artifactRoot 'preview-error.log')
    for ($attempt = 0; $attempt -lt 50 -and -not (Test-Path -LiteralPath $readyFile); $attempt++) { Start-Sleep -Milliseconds 100 }
    $previewUrl = Get-Content -LiteralPath $readyFile -Raw
    $response = Invoke-WebRequest -Uri ($previewUrl + 'resume') -NoProxy
    Assert-Browser ($response.StatusCode -eq 200 -and $response.Content.Contains('structuredResume')) 'extensionless /resume serves the standalone document'
    $publicPdfPath = Join-Path $PSScriptRoot '../sean_hanna_resume_full.pdf'
    if (Test-Path -LiteralPath $publicPdfPath) {
        $download = Invoke-WebRequest -Uri ($previewUrl + 'resume/sean_hanna_resume_full.pdf') -NoProxy
        Assert-Browser ($download.StatusCode -eq 200 -and $download.Headers['Content-Type'] -eq 'application/pdf' -and
            [Convert]::ToBase64String($download.Content) -ceq [Convert]::ToBase64String([IO.File]::ReadAllBytes($publicPdfPath))) 'public PDF URL serves the generated static file unchanged'
    }
    $null = Send-DevTools 'Emulation.setScriptExecutionDisabled' @{ value = $true }
    $null = Send-DevTools 'Emulation.setDeviceMetricsOverride' @{ width = 1280; height = 1200; deviceScaleFactor = 1; mobile = $false }
    $null = Send-DevTools 'Page.navigate' @{ url = $previewUrl + '#resume' }
    for ($attempt = 0; $attempt -lt 50; $attempt++) {
        if ((Invoke-BrowserExpression 'document.readyState') -eq 'complete') { break }
        Start-Sleep -Milliseconds 100
    }
    $shell = Invoke-BrowserExpression @'
(() => {
  const panel = document.getElementById('resume');
  const link = panel.querySelector('a');
  return { visible: link.getBoundingClientRect().height > 0, iframe: !!panel.querySelector('iframe'),
    content: !!panel.querySelector('.resume-sheet'), fallback: link.getAttribute('href') };
})()
'@
    Assert-Browser ($shell.visible -and -not $shell.iframe -and -not $shell.content -and $shell.fallback -eq 'resume.html') 'no-JavaScript resume offers a direct link without an iframe'
    $null = Send-DevTools 'Page.addScriptToEvaluateOnNewDocument' @{ source = @'
window.__resumeFetches = [];
const originalFetch = window.fetch;
window.fetch = function(resource, options) {
  const url = new URL(typeof resource === 'string' ? resource : resource.url, location.href);
  if (['/resume.html', '/resume/resume-cover.html'].includes(url.pathname)) window.__resumeFetches.push(url.pathname);
  return originalFetch.call(this, resource, options);
};
'@ }
    $null = Send-DevTools 'Emulation.setScriptExecutionDisabled' @{ value = $false }
    $null = Send-DevTools 'Page.navigate' @{ url = $previewUrl + '?demand-test#credits' }
    for ($attempt = 0; $attempt -lt 100; $attempt++) {
        if (Invoke-BrowserExpression "document.readyState === 'complete' && !!window.ResumeDownloads && document.getElementById('credits').textContent.includes('native Word resume export')") { break }
        Start-Sleep -Milliseconds 100
    }
    Assert-Browser (Invoke-BrowserExpression 'window.__resumeFetches.length === 0 && !document.querySelector("main.resume-host .resume-sheet") && !document.querySelector("main.resume-host iframe")') 'DemandJS leaves hidden resume panels unloaded'
    foreach ($route in @('resume', 'resume_cover', 'resume_cover_no_config')) {
        $null = Invoke-BrowserExpression "location.hash = '$route'; true"
        for ($attempt = 0; $attempt -lt 100; $attempt++) {
            if (Invoke-BrowserExpression "document.getElementById('$route').dataset.resumeLoaded === 'true'") { break }
            Start-Sleep -Milliseconds 100
        }
        Assert-Browser (Invoke-BrowserExpression "document.getElementById('$route').dataset.resumeLoaded === 'true' && !!document.querySelector('#$route a.resume-download-docx[download]') && !window.ResumeDocx && !window.docx") "$route offers static Word download without loading the renderer or library"
        $expectedFetches = if ($route -eq 'resume') { 1 } elseif ($route -eq 'resume_cover') { 2 } else { 3 }
        Assert-Browser (Invoke-BrowserExpression "window.__resumeFetches.length === $expectedFetches && document.querySelectorAll('#$route .resume-embedded').length === 1") "$route fetches and inserts once on first visibility"
        $null = Send-DevTools 'Emulation.setEmulatedMedia' @{ media = 'screen' }
        $null = Invoke-BrowserExpression "document.fonts.ready.then(() => true)"
        Assert-Browser (Invoke-BrowserExpression "(() => { const link = document.querySelector('#$route .resume-download-pdf'); return new URL(link.href).pathname === '/resume/sean_hanna_resume_full.pdf' && /^sean_hanna_resume_full_[0-9]{8}T[0-9]{6}Z[.]pdf$/.test(link.download); })()") "$route resolves its nested PDF link and timestamped filename"
        Assert-Browser (Invoke-BrowserExpression "(() => { const link = document.querySelector('#$route .resume-download-docx'); return new URL(link.href).pathname === '/resume/sean_hanna_resume_full.docx' && /^sean_hanna_resume_full_[0-9]{8}T[0-9]{6}Z[.]docx$/.test(link.download); })()") "$route resolves its nested Word link and timestamped filename"
        if ($route -eq 'resume') {
            $publicDocxPath = Join-Path $PSScriptRoot '../sean_hanna_resume_full.docx'
            if (Test-Path -LiteralPath $publicDocxPath) {
                $previousDownloads = @(Get-ChildItem -LiteralPath $artifactRoot -Filter 'sean_hanna_resume_full_*.docx' -File | ForEach-Object FullName)
                $null = Send-DevTools 'Network.enable'
                $null = Send-DevTools 'Network.setBlockedURLs' @{ urls = @('*vendor/docx-*', '*Resume.Word.js') }
                $null = Invoke-BrowserExpression 'document.querySelector("#resume a.resume-download-docx").download = "stale.docx"; document.querySelector("#resume a.resume-download-docx").click(); true'
                $downloadedWord = Join-Path $artifactRoot 'static-download.docx'
                Wait-ResumeWordDownload $downloadedWord $previousDownloads
                Assert-Browser ((Get-FileHash -LiteralPath $downloadedWord).Hash -ceq (Get-FileHash -LiteralPath $publicDocxPath).Hash) 'Word click downloads the prebuilt artifact unchanged with a fresh timestamp'
                Assert-Browser (Invoke-BrowserExpression '!window.docx && !window.ResumeDocx && !performance.getEntriesByType("resource").some(e => /vendor\/docx-|Resume\.Word\.js/.test(e.name))') 'Word download never loads generation dependencies'
                $null = Send-DevTools 'Network.setBlockedURLs' @{ urls = @() }
            }
            Assert-Browser (Invoke-BrowserExpression 'new URL(document.querySelector("#resume a.resume-download-pdf").href).pathname === "/resume/sean_hanna_resume_full.pdf"') 'site resume retains the standard PDF download'
            if (Test-Path -LiteralPath $publicPdfPath) {
                $previousPdfDownloads = @(Get-ChildItem -LiteralPath $artifactRoot -Filter 'sean_hanna_resume_full_*.pdf' -File | ForEach-Object FullName)
                $null = Invoke-BrowserExpression 'document.querySelector("#resume a.resume-download-pdf").download = "stale.pdf"; document.querySelector("#resume a.resume-download-pdf").click(); true'
                $pdfDownload = $null
                for ($attempt = 0; $attempt -lt 100; $attempt++) {
                    $pdfDownload = Get-ChildItem -LiteralPath $artifactRoot -Filter 'sean_hanna_resume_full_*.pdf' -File | Where-Object FullName -NotIn $previousPdfDownloads | Select-Object -First 1
                    if ($pdfDownload) { break }
                    Start-Sleep -Milliseconds 100
                }
                Assert-Browser ($null -ne $pdfDownload -and $pdfDownload.Name -match '^sean_hanna_resume_full_\d{8}T\d{6}Z( \(\d+\))?\.pdf$') 'PDF click refreshes the timestamp and downloads with the requested filename'
                Assert-Browser ((Get-FileHash -LiteralPath $pdfDownload.FullName).Hash -ceq (Get-FileHash -LiteralPath $publicPdfPath).Hash) 'timestamped PDF download preserves the embedded-data artifact'
            }
            foreach ($width in @(390, 320)) {
                $null = Send-DevTools 'Emulation.setDeviceMetricsOverride' @{ width = $width; height = 844; deviceScaleFactor = 1; mobile = $false }
                $mobile = Invoke-BrowserExpression "(() => { const sheet = document.querySelector('#resume .resume-sheet').getBoundingClientRect(); return { overflow: document.documentElement.scrollWidth > innerWidth, left: sheet.left, right: sheet.right, width: innerWidth }; })()"
                $shot = Send-DevTools 'Page.captureScreenshot' @{ format = 'png'; captureBeyondViewport = $false }
                [IO.File]::WriteAllBytes((Join-Path $artifactRoot "integrated-mobile-$width.png"), [Convert]::FromBase64String($shot.data))
                Assert-Browser (-not $mobile.overflow -and $mobile.left -ge 0 -and $mobile.right -le $mobile.width) "integrated resume fits ${width}px without clipping ($($mobile | ConvertTo-Json -Compress))"
            }
            $null = Send-DevTools 'Emulation.setDeviceMetricsOverride' @{ width = 1280; height = 1200; deviceScaleFactor = 1; mobile = $false }
        }
        $shot = Send-DevTools 'Page.captureScreenshot' @{ format = 'png'; captureBeyondViewport = $false }
        [IO.File]::WriteAllBytes((Join-Path $artifactRoot "$route.png"), [Convert]::FromBase64String($shot.data))
        if ($route -ne 'resume') {
            $changed = Invoke-BrowserExpression "(() => { const input = document.getElementById('$route-coverletter_addressee'); input.value = 'Preview Company'; input.dispatchEvent(new Event('change', {bubbles:true})); return document.getElementById('$route-coverletter_addressee_value_2').textContent; })()"
            Assert-Browser ($changed -eq 'Preview Company') "$route retains editable cover-letter fields"
        }
        $null = Send-DevTools 'Emulation.setEmulatedMedia' @{ media = 'print' }
        $pdf = Send-DevTools 'Page.printToPDF' @{ preferCSSPageSize = $true; printBackground = $true; displayHeaderFooter = $false }
        $bytes = [Convert]::FromBase64String($pdf.data)
        [IO.File]::WriteAllBytes((Join-Path $artifactRoot "$route.pdf"), $bytes)
        $count = [regex]::Matches([Text.Encoding]::ASCII.GetString($bytes), '/Type\s*/Page\b').Count
        $expectedPages = if ($route -eq 'resume') { 2 } else { 3 }
        Assert-Browser ($count -eq $expectedPages) "$route prints $expectedPages pages without other site panels"
    }
    $null = Send-DevTools 'Emulation.setEmulatedMedia' @{ media = 'screen' }
    $null = Invoke-BrowserExpression "location.hash = 'resume'; true"
    $null = Invoke-BrowserExpression 'new Promise(resolve => setTimeout(() => resolve(true), 400))'
    Assert-Browser (Invoke-BrowserExpression 'window.__resumeFetches.length === 3 && document.querySelectorAll("#resume .resume-embedded").length === 1') 'revisiting the resume reuses DemandJS content without fetching or inserting again'
    $null = Invoke-BrowserExpression "location.hash = 'credits'; true"
    for ($attempt = 0; $attempt -lt 50; $attempt++) {
        if (Invoke-BrowserExpression "document.getElementById('credits').textContent.includes('native Word resume export')") { break }
        Start-Sleep -Milliseconds 100
    }
    Assert-Browser (Invoke-BrowserExpression "document.getElementById('credits').getBoundingClientRect().height > 100 && document.getElementById('credits').textContent.includes('native Word resume export')") 'unrelated site navigation and DemandJS content still work'
    Assert-Browser (Invoke-BrowserExpression '!document.querySelector("a[href*=\".private-resume\"], link[href*=\".private-resume\"]")') 'public site contains no private package links'
    foreach ($route in @('resume/.private-resume/example/output/resume.html','resume/.private-resume/example/templates/resume.html','resume/.private-resume/packages/example-resume-private.zip','resume/data/resume.json','resume/scripts/Build-Resume.ps1','resume/templates/standard.html','resume/docs/resume-architecture.md')) {
        $blocked = Invoke-WebRequest -Uri ($previewUrl + $route) -NoProxy -SkipHttpErrorCheck
        Assert-Browser ($blocked.StatusCode -in @(403,404) -and $blocked.RawContentLength -eq 0) "public preview refuses $route"
    }
    if ($PrivatePackagePath) {
        # Package-selected filenames must never overwrite the standard exports.
        $publicArtifactRoot = $artifactRoot
        try {
            $artifactRoot = Join-Path $publicArtifactRoot 'private'
            $null = New-Item -ItemType Directory -Path $artifactRoot -Force
            $null = Send-DevTools 'Browser.setDownloadBehavior' @{ behavior = 'allow'; downloadPath = $artifactRoot }
            . (Join-Path $PrivatePackagePath $privateManifest.browserChecks)
        } finally { $artifactRoot = $publicArtifactRoot }
    }
    Write-Host "Browser QA passed. Screenshots and PDF: $artifactRoot"
}
finally {
    if ($preview -and -not $preview.HasExited) { Stop-Process -Id $preview.Id -ErrorAction SilentlyContinue }
    Stop-ResumeBrowser
}
