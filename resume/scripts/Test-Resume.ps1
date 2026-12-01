#Requires -Version 7.4
[CmdletBinding()]
param(
    [string] $DataPath = (Join-Path $PSScriptRoot '../data/resume.json'),
    [string[]] $ProfilePath,
    [string] $ProfileSchemaPath = (Join-Path $PSScriptRoot '../data/profile.schema.json'),
    [string] $ProfileValidationPath,
    [switch] $ForPublication,
    [switch] $PassThru
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$schemaRoot = Join-Path $PSScriptRoot '../data'
$problems = [System.Collections.Generic.List[string]]::new()
$notices = [System.Collections.Generic.List[string]]::new()

function Read-ValidatedJson([string] $Path, [string] $Schema) {
    $json = Get-Content -LiteralPath $Path -Raw
    $schemaErrors = @()
    if (-not (Test-Json -Json $json -SchemaFile $Schema -ErrorAction SilentlyContinue -ErrorVariable schemaErrors)) {
        throw "Schema validation failed for ${Path}: $($schemaErrors -join '; ')"
    }
    return ConvertFrom-Json -InputObject $json -AsHashtable -Depth 100
}

# A month/year denotes a range, not an invented exact day. Overlapping partial
# dates are allowed; only provably reversed or out-of-bounds dates are rejected.
function Get-DateBounds([string] $Value, [string] $Location) {
    if (-not $Value) { return $null }
    try {
        $parts = $Value.Split('-')
        $year = [int]$parts[0]
        $month = if ($parts.Count -ge 2) { [int]$parts[1] } else { 1 }
        $day = if ($parts.Count -eq 3) { [int]$parts[2] } else { 1 }
        $first = [datetime]::new($year, $month, $day)
        $last = switch ($parts.Count) {
            1 { [datetime]::new($year, 12, 31) }
            2 { [datetime]::new($year, $month, [datetime]::DaysInMonth($year, $month)) }
            3 { $first }
        }
        return @{ First = $first; Last = $last }
    }
    catch {
        $problems.Add("Invalid calendar date at ${Location}: '$Value'.")
        return $null
    }
}

function Test-DateOrder($Start, $End, [string] $Location) {
    $first = Get-DateBounds $Start "$Location.start"
    $last = Get-DateBounds $End "$Location.end"
    if ($first -and $last -and $first.First -gt $last.Last) {
        $problems.Add("Reversed dates at ${Location}: '$Start' is after '$End'.")
    }
}

$referenceTypes = @{
    organizationId = 'organizations'; employmentId = 'employment'
    employmentIds = 'employment'; engagementIds = 'engagements'
    projectIds = 'projects'; skillIds = 'skills'; credentialIds = 'credentials'
    educationIds = 'education'; industryIds = 'industries'
}

function Test-ReferencesAndDates($Value, [string] $Location) {
    if ($Value -is [System.Collections.IDictionary]) {
        foreach ($key in $Value.Keys) {
            $child = $Value[$key]
            if ($referenceTypes.ContainsKey($key)) {
                foreach ($id in @($child)) {
                    if (-not $byType[$referenceTypes[$key]].ContainsKey($id)) {
                        $problems.Add("Unresolved $($referenceTypes[$key]) reference '$id' at $Location.$key.")
                    }
                }
            }
            if ($key -in @('date', 'startDate', 'completionDate', 'issuedDate', 'receivedDate', 'lastUsed', 'asOf')) {
                $null = Get-DateBounds $child "$Location.$key"
            }
            Test-ReferencesAndDates $child "$Location.$key"
        }
        if ($Value.Contains('start') -and $Value.Contains('end') -and $Value.Contains('state')) {
            Test-DateOrder $Value.start $Value.end $Location
        }
        foreach ($pair in @(@('startDate', 'completionDate'), @('completionDate', 'issuedDate'), @('completionDate', 'receivedDate'), @('issuedDate', 'receivedDate'))) {
            if ($Value.Contains($pair[0]) -and $Value.Contains($pair[1])) {
                Test-DateOrder $Value[$pair[0]] $Value[$pair[1]] "$Location ($($pair -join ' -> '))"
            }
        }
    }
    elseif ($Value -is [array]) {
        for ($i = 0; $i -lt $Value.Count; $i++) {
            Test-ReferencesAndDates $Value[$i] "$Location[$i]"
        }
    }
}

function Test-Publication($Record, [string] $Location) {
    if ($Record.publication -ne 'ready') {
        $message = "$Location selects '$($Record.id)' with publication='$($Record.publication)'."
        if ($ForPublication) { $problems.Add($message) } else { $notices.Add($message) }
    }
}

function Test-SelectedIds($Ids, [string] $Type, [string] $Location, $Selection) {
    foreach ($id in $Ids) {
        if (-not $byType[$Type].ContainsKey($id)) {
            $problems.Add("Unresolved $Type reference '$id' at $Location.")
        }
        elseif ($null -ne $Selection -and $id -cnotin $Selection) {
            $problems.Add("'$id' at $Location is not selected in content.$Type.")
        }
    }
}

$data = Read-ValidatedJson $DataPath (Join-Path $schemaRoot 'resume.schema.json')
$collections = @('organizations', 'employment', 'engagements', 'accomplishments', 'projects', 'skills', 'education', 'credentials', 'industries', 'additional')
$allIds = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
$byType = @{}
foreach ($collection in $collections) {
    $byType[$collection] = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::Ordinal)
    foreach ($record in $data[$collection]) {
        if (-not $allIds.Add($record.id)) { $problems.Add("Duplicate ID '$($record.id)' in $collection.") }
        $byType[$collection][$record.id] = $record
    }
}
Test-ReferencesAndDates $data 'resume'

foreach ($job in $data.employment) {
    $previous = $job.dates.start
    foreach ($transition in $job.transitions) {
        Test-DateOrder $previous $transition.date "$($job.id).transitions"
        Test-DateOrder $transition.date $job.dates.end "$($job.id).transition/employment end"
        $previous = $transition.date
    }
}

foreach ($engagement in $data.engagements) {
    if (-not $byType.employment.ContainsKey($engagement.employmentId)) { continue }
    $job = $byType.employment[$engagement.employmentId]
    Test-DateOrder $job.dates.start $engagement.dates.start "$($engagement.id).start/employment start"
    Test-DateOrder $engagement.dates.end $job.dates.end "$($engagement.id).end/employment end"
    Test-DateOrder $engagement.dates.start $job.dates.end "$($engagement.id).start/employment end"
    Test-DateOrder $job.dates.start $engagement.dates.end "$($engagement.id).end/employment start"
    if ($engagement.dates.state -eq 'ongoing' -and $job.dates.state -eq 'completed') {
        $problems.Add("Ongoing engagement '$($engagement.id)' belongs to completed employment '$($job.id)'.")
    }
}

if (-not $ProfilePath) {
    $ProfilePath = @(Get-ChildItem -LiteralPath (Join-Path $schemaRoot 'profiles') -Filter '*.json' -File | Sort-Object Name | ForEach-Object FullName)
}
if ($ProfilePath.Count -eq 0) { throw 'No profile files found.' }
$profileIds = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
foreach ($path in $ProfilePath) {
    $profile = Read-ValidatedJson $path $ProfileSchemaPath
    $label = "Profile '$($profile.id)'"
    if (-not $profileIds.Add($profile.id)) { $problems.Add("Duplicate profile ID '$($profile.id)'.") }
    foreach ($type in $profile.content.Keys) {
        Test-SelectedIds $profile.content[$type] $type "$label.content.$type" $null
        foreach ($id in $profile.content[$type]) {
            if (-not $byType[$type].ContainsKey($id)) { continue }
            $record = $byType[$type][$id]
            Test-Publication $record $label
            # Associations are evidence, not implicit content selection. Only
            # parent employment/organization identity is a required dependency.
            if ($type -eq 'engagements' -and $byType.employment.ContainsKey($record.employmentId)) {
                if ($record.employmentId -cnotin $profile.content.employment) {
                    $problems.Add("$label engagement '$id' requires selected employment '$($record.employmentId)'.")
                }
            }
            if ($type -eq 'employment') {
                $organizationIds = @($record.organizationId) + @($record.transitions | ForEach-Object organizationId)
                foreach ($organizationId in $organizationIds) {
                    if ($byType.organizations.ContainsKey($organizationId)) { Test-Publication $byType.organizations[$organizationId] $label }
                }
            }
        }
    }
    if ($null -ne $profile.summaryVariant -and -not $data.person.summaryVariants.Contains($profile.summaryVariant)) {
        $problems.Add("$label has unknown summary variant '$($profile.summaryVariant)'.")
    }
    foreach ($id in $profile.wording.summaries.Keys) {
        $record = $null
        foreach ($type in @('employment', 'engagements')) {
            if ($byType[$type].ContainsKey($id) -and $id -cin $profile.content[$type]) { $record = $byType[$type][$id] }
        }
        $variant = $profile.wording.summaries[$id]
        if (-not $record -or -not $record.Contains('summaryVariants') -or -not $record.summaryVariants.Contains($variant)) {
            $problems.Add("$label has unknown or unselected summary variant '$id/$variant'.")
        }
    }
    foreach ($id in $profile.wording.accomplishments.Keys) {
        $variant = $profile.wording.accomplishments[$id]
        if (-not $byType.accomplishments.ContainsKey($id) -or $id -cnotin $profile.content.accomplishments -or
            -not $byType.accomplishments[$id].Contains('variants') -or -not $byType.accomplishments[$id].variants.Contains($variant)) {
            $problems.Add("$label has unknown or unselected accomplishment variant '$id/$variant'.")
        }
    }
    Test-SelectedIds $profile.presentation.emphasizedSkills 'skills' "$label.emphasizedSkills" $profile.content.skills
    if ('accomplishments' -cnotin $profile.presentation.sectionOrder) {
        foreach ($id in $profile.content.accomplishments) {
            if (-not $byType.accomplishments.ContainsKey($id)) { continue }
            $record = $byType.accomplishments[$id]
            $hasParent = $false
            foreach ($pair in @(@('employmentIds', 'employment'), @('engagementIds', 'engagements'), @('projectIds', 'projects'))) {
                foreach ($parentId in $record[$pair[0]]) {
                    if ($parentId -cin $profile.content[$pair[1]]) { $hasParent = $true }
                }
            }
            if (-not $hasParent) { $problems.Add("$label accomplishment '$id' has no selected parent or accomplishments section.") }
        }
    }
    foreach ($section in $profile.presentation.pageBreakBefore) {
        if ($section -cnotin $profile.presentation.sectionOrder) { $problems.Add("$label page break targets absent section '$section'.") }
    }
    if ($ProfileValidationPath) { . $ProfileValidationPath }
}

if ($problems.Count) { throw "Resume validation failed ($($problems.Count)):`n- $($problems -join "`n- ")" }
foreach ($notice in $notices) { Write-Warning $notice }
$result = [pscustomobject]@{
    Valid = $true
    Records = $allIds.Count
    Profiles = @($profileIds | Sort-Object)
    PublicationChecked = [bool]$ForPublication
    Warnings = @($notices)
}
if ($PassThru) { $result }
else { Write-Host "Validated $($result.Records) records and $($profileIds.Count) profile(s). Publication checks: $([bool]$ForPublication)." }
