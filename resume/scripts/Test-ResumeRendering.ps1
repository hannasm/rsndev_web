#Requires -Version 7.4
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$dataText = Get-Content -LiteralPath (Join-Path $root 'data/resume.json') -Raw
$profileText = Get-Content -LiteralPath (Join-Path $root 'data/profiles/standard.json') -Raw
$fixtureRoot = Join-Path $root ('.resume-render-tests-' + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $fixtureRoot
$dataPath = Join-Path $fixtureRoot 'data.json'
$profilePath = Join-Path $fixtureRoot 'profile.json'
$htmlPath = Join-Path $fixtureRoot 'resume-standard.html'
$payloadPath = Join-Path $fixtureRoot 'resume-standard.json'
$builder = Join-Path $PSScriptRoot 'Build-Resume.ps1'
$passed = 0

function Assert-Render([bool] $Condition, [string] $Message) {
    if (-not $Condition) { throw "FAIL $Message" }
    $script:passed++
    Write-Host "PASS $Message"
}
function Write-Fixtures($Data, $Profile) {
    $Data | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $dataPath -Encoding utf8
    $Profile | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $profilePath -Encoding utf8
}
function Build-Fixtures { & $builder -DataPath $dataPath -ProfilePath $profilePath -OutputDirectory $fixtureRoot 6>$null }
function Assert-BuildFails([string] $Expected) {
    $failure = ''
    try { Build-Fixtures } catch { $failure = $_.Exception.Message }
    Assert-Render ($failure.Contains($Expected)) "build rejects $Expected"
}

try {
    $data = ConvertFrom-Json $dataText -AsHashtable -Depth 100
    $profile = ConvertFrom-Json $profileText -AsHashtable -Depth 100
    $data.skills += @(@{ id = 'skill-unselected'; name = 'Unused example'; categories = @('tool')
        contexts = @('unspecified'); publication = 'ready'; sources = @('user-brief') })
    Write-Fixtures $data $profile
    Build-Fixtures
    $html = Get-Content -LiteralPath $htmlPath -Raw
    $payloadText = Get-Content -LiteralPath $payloadPath -Raw
    $payload = ConvertFrom-Json $payloadText -AsHashtable -Depth 100
    Assert-Render ($html.StartsWith('<!doctype html>') -and $html.Contains('<html lang="en">')) 'standalone semantic HTML document'
    Assert-Render ($html.Contains('<script src="resume-downloads.js" defer></script>') -and $html.Contains('<script type="application/json" class="resume-export-data">') -and $html.Contains('href="sean_hanna_resume_full.docx"') -and -not $html.Contains('Resume.Word.js')) 'static Word download retains selected JSON without loading the renderer'
    Assert-Render ((Get-Content -LiteralPath (Join-Path $fixtureRoot 'resume.html') -Raw) -ceq $html) 'public resume alias uses the same generated document'
    $shell = Get-Content -LiteralPath (Join-Path $root '../index.html') -Raw
    Assert-Render (-not (Test-Path (Join-Path $fixtureRoot 'index.html'))) 'build never writes index.html'
    Assert-Render ($shell.Contains('<link rel="prefetch" href="resume.html" type="text/html" class="demand" />') -and $shell -notmatch '<iframe|data-resume-src|resume-export-data|GENERATED:resume|\.private-resume') 'site shell uses DemandJS for separate resume content without iframes or private routes'
    Assert-Render ($html.Contains('Callibrity acquired by CGI in Sep 2026.') -and $html.Contains('Feb 2026')) 'acquisition and continuous employment both represented'
    Assert-Render ($html.Contains('Completed Apr 2026') -and -not $html.Contains('Jun 2026')) 'MIT completion shown without receipt metadata'
    $ids = @([regex]::Matches($html, '\bid="([^"]+)"') | ForEach-Object { $_.Groups[1].Value })
    Assert-Render ($ids.Count -eq @($ids | Select-Object -Unique).Count) 'generated IDs are unique'
    foreach ($type in @('employment', 'projects', 'education', 'credentials', 'skills', 'accomplishments')) {
        foreach ($id in $profile.content[$type]) {
            Assert-Render (@($ids | Where-Object { $_ -ceq $id }).Count -eq 1) "selected record appears once: $id"
        }
    }
    $projects = @($payload.sections | Where-Object id -eq 'projects')[0]
    Assert-Render ($projects.items[0].accomplishments[0].id -eq 'accomplishment-mqtt-upstream') 'upstream contribution allocated to its independent project'
    $skills = @($payload.sections | Where-Object id -eq 'skills')[0]
    $powershell = @($skills.items | Where-Object id -eq 'skill-powershell')[0]
    Assert-Render ('development' -cin $powershell.groups -and 'systems' -cin $powershell.groups) 'skill filtering supports multiple categories'
    Assert-Render ($payloadText -notmatch '"(sources|publication|disclosure|receivedDate|assessment|wording)"') 'browser payload excludes editorial and unselected metadata'
    Assert-Render ($payloadText -notmatch 'skill-unselected|Unused example') 'unselected records absent from browser payload'
    $jsonLdText = [regex]::Match($html, '<script type="application/ld\+json" id="structuredResume">([\s\S]*?)</script>').Groups[1].Value
    Assert-Render (Test-Json -Json $jsonLdText) 'JSON-LD is strict JSON'
    $jsonLd = ConvertFrom-Json $jsonLdText -AsHashtable -Depth 100
    Assert-Render ($jsonLd['@graph'][0].name -eq $payload.person.name -and $jsonLd['@graph'][0].knowsAbout.Count -eq $skills.items.Count) 'JSON-LD uses the same resolved identity and skills'
    Assert-Render ($jsonLd['@graph'][0].worksFor.Count -eq 1 -and $jsonLd['@graph'][0].worksFor[0].name -eq 'CGI') 'JSON-LD distinguishes current employer from employment history'
    Assert-Render ($jsonLd['@graph'][0].hasCredential.Count -eq 2 -and $jsonLd['@graph'][0].hasCredential[1].credentialCategory -eq 'Course completion') 'JSON-LD distinguishes degree and course completion'

    $before = (Get-FileHash -LiteralPath $htmlPath).Hash
    Build-Fixtures
    Assert-Render ((Get-FileHash -LiteralPath $htmlPath).Hash -eq $before) 'repeat builds are deterministic'
    & $builder -DataPath $dataPath -ProfilePath $profilePath -OutputDirectory $fixtureRoot -Check 6>$null
    Add-Content -LiteralPath $htmlPath -Value 'stale fixture'
    $staleHash = (Get-FileHash -LiteralPath $htmlPath).Hash
    $failure = ''
    try { & $builder -DataPath $dataPath -ProfilePath $profilePath -OutputDirectory $fixtureRoot -Check 6>$null } catch { $failure = $_.Exception.Message }
    Assert-Render ($failure.Contains('stale') -and (Get-FileHash -LiteralPath $htmlPath).Hash -eq $staleHash) '-Check detects stale output without changing it'

    # User text resembling markup or template syntax remains inert in HTML and
    # in JSON-LD. This is also a regression for sequential token substitution.
    $data.person.name = '</script><img src=x onerror=alert(1)> {{SECTIONS}} & "test"'
    $data.person.summary = 'Literal {{NAME}} and <b>text</b>.'
    Write-Fixtures $data $profile
    Build-Fixtures
    $escapedHtml = Get-Content -LiteralPath $htmlPath -Raw
    Assert-Render ($escapedHtml -notmatch '<img src=x|<b>text</b>' -and $escapedHtml.Contains('&lt;img') -and $escapedHtml.Contains('Literal {{NAME}}')) 'HTML escaping and single-pass template substitution'
    $escapedLd = [regex]::Match($escapedHtml, '<script type="application/ld\+json" id="structuredResume">([\s\S]*?)</script>').Groups[1].Value
    Assert-Render ((ConvertFrom-Json $escapedLd -AsHashtable -Depth 100)['@graph'][0].name -eq $data.person.name) 'JSON-LD escaping round-trips markup safely'

    $data = ConvertFrom-Json $dataText -AsHashtable -Depth 100
    $data.person.summaryVariants = @{ tailored = 'Explicit summary variant.' }
    $projectId = $profile.content.projects[0]
    ($data.projects | Where-Object id -CEQ $projectId).summaryVariants = @{ concise = 'Selected project summary.'; alternate = 'Unselected project summary.' }
    $profile.wording.summaries[$projectId] = 'concise'
    ($data.accomplishments | Where-Object id -CEQ 'accomplishment-platform-scale').variants = @{ concise = 'Explicit accomplishment variant.' }
    $data.education[0].summaryVariants = @{ detailed = 'Selected academic project <details>.'; private = 'Unselected education variant.' }
    $data.credentials[0].summaryVariants = @{ detailed = 'Selected ML coursework detail.'; private = 'Unselected credential variant.' }
    $profile.summaryVariant = 'tailored'
    $profile.wording.accomplishments['accomplishment-platform-scale'] = 'concise'
    $profile.wording.summaries[$data.education[0].id] = 'detailed'
    $profile.wording.summaries[$data.credentials[0].id] = 'detailed'
    $profile.presentation.sectionOrder = @('summary', 'employment', 'skills', 'projects', 'education', 'credentials')
    $profile.presentation.pageBreakBefore = @('education')
    Write-Fixtures $data $profile
    Build-Fixtures
    $variantHtml = Get-Content -LiteralPath $htmlPath -Raw
    Assert-Render ($variantHtml.Contains('Explicit summary variant.') -and $variantHtml.Contains('Explicit accomplishment variant.')) 'named wording variants used without changing canonical statements'
    Assert-Render ($variantHtml.Contains('Selected academic project &lt;details&gt;.') -and $variantHtml.Contains('Selected ML coursework detail.')) 'education and credential variants render with HTML escaping'
    $variantPayload = Get-Content -LiteralPath $payloadPath -Raw
    Assert-Render ($variantPayload.Contains('Selected project summary.') -and $variantHtml.Contains('Selected project summary.') -and -not $variantHtml.Contains('Unselected project summary.')) 'project wording reaches the document and export without exposing alternatives'
    Assert-Render ($variantPayload -notmatch 'Unselected education variant|Unselected credential variant|summaryVariants') 'academic variants export only selected wording'
    Assert-Render ($variantHtml.IndexOf('id="section-employment"') -lt $variantHtml.IndexOf('id="section-skills"')) 'profile controls section order'
    Assert-Render ($variantHtml.Contains('class="resume-section resume-page-break" id="section-education"')) 'profile controls explicit page breaks'

    $profile.wording.summaries[$data.education[0].id] = 'missing'
    Write-Fixtures $data $profile
    Assert-BuildFails 'unknown or unselected summary variant'
    $profile.wording.summaries[$data.education[0].id] = 'detailed'
    $profile.content.credentials = @()
    Write-Fixtures $data $profile
    Assert-BuildFails 'unknown or unselected summary variant'

    $profile = ConvertFrom-Json $profileText -AsHashtable -Depth 100
    Write-Fixtures $data $profile
    Build-Fixtures
    $defaultPayload = Get-Content -LiteralPath $payloadPath -Raw | ConvertFrom-Json -AsHashtable -Depth 100
    $education = @($defaultPayload.sections | Where-Object id -CEQ 'education')[0].items[0]
    $credential = @($defaultPayload.sections | Where-Object id -CEQ 'credentials')[0].items[0]
    Assert-Render ($education.summary -ceq ('Relevant coursework: ' + ($data.education[0].coursework -join ', ') + '.') -and $credential.summary -ceq $data.credentials[0].description) 'profiles without academic variants retain their original summaries'

    $profile = ConvertFrom-Json $profileText -AsHashtable -Depth 100
    $profile.presentation.sectionOrder = @('summary', 'skills', 'employment', 'projects', 'credentials')
    Write-Fixtures $data $profile
    Assert-BuildFails "requires a 'education' section"
    $profile.content.education = @()
    Write-Fixtures $data $profile
    Build-Fixtures
    Assert-Render (-not (Get-Content -LiteralPath $htmlPath -Raw).Contains('href="#section-education"')) 'navigation only links to rendered sections'

    $profile = ConvertFrom-Json $profileText -AsHashtable -Depth 100
    $profile.presentation.fontFamily = 'Arial; color:red'
    Write-Fixtures $data $profile
    Assert-BuildFails 'fontFamily must be a plain font name'
    $profile = ConvertFrom-Json $profileText -AsHashtable -Depth 100
    $data.credentials[0].publication = 'review'
    Write-Fixtures $data $profile
    Assert-BuildFails "publication='review'"
    Write-Host "$passed rendering checks passed."
}
finally {
    # Flat fixture directory with known files, not a recursive workspace cleanup.
    foreach ($name in @('data.json', 'profile.json', 'resume-standard.html', 'resume-standard.json', 'resume-standard.css', 'resume-print.css', 'resume.html', 'resume-cover.html', 'cover.html', 'resume-downloads.js')) {
        $path = Join-Path $fixtureRoot $name
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
    }
    $vendorPath = [IO.Path]::GetFullPath((Join-Path $fixtureRoot 'vendor'))
    if ($vendorPath.StartsWith([IO.Path]::GetFullPath($fixtureRoot) + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase) -and (Test-Path -LiteralPath $vendorPath)) {
        Remove-Item -LiteralPath $vendorPath -Recurse -Force
    }
    Remove-Item -LiteralPath $fixtureRoot
}
