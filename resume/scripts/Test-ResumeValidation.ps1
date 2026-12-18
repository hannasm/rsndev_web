#Requires -Version 7.4
[CmdletBinding()]
param()

# Dependency-free regression checks for the validation contract. Every case uses
# isolated temporary JSON; the canonical data and profiles are never modified.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$dataText = Get-Content -LiteralPath (Join-Path $root 'data/resume.json') -Raw
$standardText = Get-Content -LiteralPath (Join-Path $root 'data/profiles/standard.json') -Raw
# Synthetic schema fixture; public validation needs no private template package.
$synthetic = $standardText | ConvertFrom-Json -AsHashtable -Depth 100
$synthetic.template = 'standard'
$synthetic.id = 'test-consulting'
$synthetic.content.engagements = @('engagement-example')
$synthetic.presentation.sectionOrder += 'engagements'
$synthetic.presentation.pageBreakBefore = @()
$engagementText = $synthetic | ConvertTo-Json -Depth 100
$fixtureRoot = Join-Path $root ('.resume-validation-tests-' + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $fixtureRoot
$fixtureDataPath = Join-Path $fixtureRoot 'resume.json'
$fixtureProfilePath = Join-Path $fixtureRoot 'profile.json'
$passed = 0

function Invoke-Case {
    param(
        [string] $Name,
        [scriptblock] $Change = {},
        [string] $ExpectedError,
        [switch] $Engagement,
        [switch] $PublicSource,
        [switch] $ForPublication
    )
    $fixtureData = ConvertFrom-Json $dataText -AsHashtable -Depth 100
    $fixtureData.engagements = @(@{
        id = 'engagement-example'; employmentId = $fixtureData.employment[0].id
        name = 'Example project'; nameKind = 'descriptive'; client = $null; role = 'Consultant'
        dates = $fixtureData.employment[0].dates.Clone()
        summary = 'Example summary'; responsibilities = @('Example work')
        businessContext = 'Example context'; disclosure = 'Synthetic fixture'
        publication = 'ready'; sources = @('user-brief')
    })
    $fixtureProfile = ConvertFrom-Json $(if ($Engagement) { $engagementText } else { $standardText }) -AsHashtable -Depth 100
    if ($PublicSource) { $fixtureData.engagements = @() }
    & $Change $fixtureData $fixtureProfile
    $fixtureData | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $fixtureDataPath -Encoding utf8
    $fixtureProfile | ConvertTo-Json -Depth 100 | Set-Content -LiteralPath $fixtureProfilePath -Encoding utf8
    $failure = $null
    try {
        $null = & (Join-Path $PSScriptRoot 'Test-Resume.ps1') -DataPath $fixtureDataPath -ProfilePath $fixtureProfilePath -PublicSource:$PublicSource -ForPublication:$ForPublication -PassThru -WarningAction SilentlyContinue
    }
    catch { $failure = $_.Exception.Message }
    if ($ExpectedError) {
        if (-not $failure -or -not $failure.Contains($ExpectedError)) {
            throw "FAIL ${Name}: expected '$ExpectedError'; received '$failure'."
        }
    }
    elseif ($failure) { throw "FAIL ${Name}: $failure" }
    $script:passed++
    Write-Host "PASS $Name"
}

try {
    Invoke-Case 'public source passes without private records' -PublicSource
    Invoke-Case 'public source rejects personal variants' {
        param($d, $p) $d.person.summaryVariants = @{ example = 'Example wording' }
    } -PublicSource -ExpectedError 'Keep summaryVariants'
    Invoke-Case 'public source rejects record variants' {
        param($d, $p) $d.accomplishments[0].variants = @{ example = 'Example wording' }
    } -PublicSource -ExpectedError 'Keep variants'
    Invoke-Case 'public source rejects assessment notes' {
        param($d, $p) $d.skills[0].assessment = @{ asOf = '2026-11'; basis = 'Example evidence' }
    } -PublicSource -ExpectedError 'Keep assessment'
    Invoke-Case 'public source rejects hidden records' {
        param($d, $p) $p.content.skills = @($p.content.skills | Where-Object { $_ -ne 'skill-python' })
    } -PublicSource -ExpectedError 'Unselected record in public source'
    Invoke-Case 'standard publication passes despite unselected review records' -ForPublication
    $provisionalEngagement = {
        param($d, $p)
        $d.engagements[0].publication = 'review'
    }
    Invoke-Case 'draft permits unresolved engagement' $provisionalEngagement -Engagement
    Invoke-Case 'publication rejects provisional engagement' $provisionalEngagement -Engagement -ForPublication -ExpectedError "publication='review'"
    Invoke-Case 'global duplicate IDs' { param($d, $p) $d.projects[0].id = $d.employment[0].id } -ExpectedError 'Duplicate ID'
    Invoke-Case 'missing required property' { param($d, $p) $d.person.Remove('name') } -ExpectedError 'Schema validation failed'
    Invoke-Case 'private templates require their own explicit schema' { param($d, $p) $p.template = 'example' } -ExpectedError 'Schema validation failed'
    Invoke-Case 'unknown property catches typos' { param($d, $p) $d.skills[0].proficency = 4 } -ExpectedError 'Schema validation failed'
    Invoke-Case 'unresolved employer' { param($d, $p) $d.employment[0].organizationId = 'org-missing' } -ExpectedError 'Unresolved organizations reference'
    Invoke-Case 'unresolved accomplishment skill' { param($d, $p) $d.accomplishments[0].skillIds += 'skill-missing' } -ExpectedError 'Unresolved skills reference'
    Invoke-Case 'wrong entity type in profile' { param($d, $p) $p.content.skills += 'employment-epsilon' } -ExpectedError 'Unresolved skills reference'
    Invoke-Case 'impossible calendar date' { param($d, $p) $d.credentials[0].completionDate = '2026-02-30' } -ExpectedError 'Invalid calendar date'
    Invoke-Case 'invalid month syntax' { param($d, $p) $d.credentials[0].completionDate = '2026-13' } -ExpectedError 'Schema validation failed'
    Invoke-Case 'reversed employment dates' { param($d, $p) $d.employment[1].dates.end = '2009-01' } -ExpectedError 'Reversed dates'
    Invoke-Case 'ongoing record cannot have end date' { param($d, $p) $d.employment[0].dates.end = '2026-10' } -ExpectedError 'Schema validation failed'
    Invoke-Case 'acquisition before employment' { param($d, $p) $d.employment[0].transitions[0].date = '2025-12' } -ExpectedError 'Reversed dates'
    Invoke-Case 'engagement before employment' { param($d, $p) $d.engagements[0].dates.start = '2025-01' } -ExpectedError 'Reversed dates'
    Invoke-Case 'certificate receipt before completion' { param($d, $p) $d.credentials[0].receivedDate = '2025-12' } -ExpectedError 'Reversed dates'
    Invoke-Case 'partial date overlap is not false precision' { param($d, $p) $d.credentials[0].receivedDate = '2026' }
    Invoke-Case 'invalid proficiency level' {
        param($d, $p) $d.skills[0].assessment = @{ asOf = '2026-11'; basis = 'Test fixture'; level = 5 }
    } -ExpectedError 'Schema validation failed'
    Invoke-Case 'years independent of proficiency' {
        param($d, $p) $d.skills[0].assessment = @{ asOf = '2026-11'; basis = 'Test fixture'; experience = @{ years = 0.5; approximate = $true; scope = 'recent-hands-on' } }
    }
    Invoke-Case 'negative years rejected' {
        param($d, $p) $d.skills[0].assessment = @{ asOf = '2026-11'; basis = 'Test fixture'; experience = @{ years = -1; approximate = $true; scope = 'overall' } }
    } -ExpectedError 'Schema validation failed'
    Invoke-Case 'unselected emphasized skill' {
        param($d, $p)
        $p.content.skills = @($p.content.skills | Where-Object { $_ -ne 'skill-python' })
        $p.presentation.emphasizedSkills += 'skill-python'
    } -ExpectedError 'is not selected'
    Invoke-Case 'unknown summary variant' { param($d, $p) $p.summaryVariant = 'missing' } -ExpectedError 'unknown summary variant'
    Invoke-Case 'unknown accomplishment wording' { param($d, $p) $p.wording.accomplishments['accomplishment-platform-scale'] = 'missing' } -ExpectedError 'unknown or unselected accomplishment variant'
    Invoke-Case 'explicit canonical wording variant' {
        param($d, $p)
        ($d.accomplishments | Where-Object id -CEQ 'accomplishment-platform-scale').variants = @{ concise = 'Test fixture alternative wording.' }
        $p.wording.accomplishments['accomplishment-platform-scale'] = 'concise'
    }
    Invoke-Case 'page break for absent section' { param($d, $p) $p.presentation.pageBreakBefore = @('additional') } -ExpectedError 'absent section'
    Invoke-Case 'accomplishment cannot silently disappear' {
        param($d, $p) $p.content.employment = @('employment-callibrity-cgi'); $p.content.projects = @()
    } -ExpectedError 'no selected parent or accomplishments section'
    Invoke-Case 'standalone accomplishment section' {
        param($d, $p)
        $p.content.employment = @('employment-callibrity-cgi')
        $p.content.projects = @()
        $p.presentation.sectionOrder += 'accomplishments'
    }
    Invoke-Case 'engagement requires selected parent employment' { param($d, $p) $p.content.employment = @('employment-epsilon') } -Engagement -ExpectedError 'requires selected employment'
    Invoke-Case 'acquired organization is a publication dependency' { param($d, $p) $d.organizations[1].publication = 'review' } -ForPublication -ExpectedError "publication='review'"
    Invoke-Case 'excluded selected record cannot publish' { param($d, $p) $d.credentials[0].publication = 'excluded' } -ForPublication -ExpectedError "publication='excluded'"

    # Strict parsing must happen before ConvertFrom-Json can accept loose JSON.
    Set-Content -LiteralPath $fixtureDataPath -Value '{"schemaVersion":1,}' -Encoding utf8
    $rejected = $false
    try {
        $null = & (Join-Path $PSScriptRoot 'Test-Resume.ps1') -DataPath $fixtureDataPath -ProfilePath $fixtureProfilePath -PassThru -WarningAction SilentlyContinue
    }
    catch { $rejected = $_.Exception.Message.Contains('Schema validation failed') }
    if (-not $rejected) { throw 'FAIL strict JSON parsing: trailing comma was accepted.' }
    $passed++
    Write-Host 'PASS strict JSON parsing'
    Write-Host "$passed validation checks passed."
}
finally {
    # Only these two known fixture files are removed; no recursive deletion.
    foreach ($path in @($fixtureDataPath, $fixtureProfilePath)) {
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
    }
    Remove-Item -LiteralPath $fixtureRoot
}
