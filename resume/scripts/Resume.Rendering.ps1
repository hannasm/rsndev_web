# Shared, dependency-free projection and rendering functions. Source values are
# plain text, never executable templates or HTML. Dot-source from Build-Resume.
Set-StrictMode -Version Latest

function ConvertTo-ResumeHtmlText([AllowNull()][string] $Value) {
    return [System.Net.WebUtility]::HtmlEncode($Value)
}

function Format-ResumeDate([AllowNull()][string] $Value) {
    if (-not $Value) { return '' }
    if ($Value.Length -eq 4) { return $Value }
    # Public resume dates use month precision; canonical data retains exact days.
    $date = [datetime]::ParseExact($Value.Substring(0, 7), 'yyyy-MM', [cultureinfo]::InvariantCulture)
    return $date.ToString('MMM yyyy', [cultureinfo]::InvariantCulture)
}

function Format-ResumeRange($Dates) {
    $start = Format-ResumeDate $Dates.start
    $end = if ($Dates.state -eq 'ongoing') { 'Present' } else { Format-ResumeDate $Dates.end }
    if ($start -and $end) { return "$start – $end" }
    if ($start) { return "From $start" }
    if ($end -eq 'Present') { return 'Current engagement' }
    if ($end) { return "Through $end" }
    return ''
}

function Resolve-ResumeDocument($Data, $Profile) {
    if ($Profile.template -ne 'standard') { throw "HTML template '$($Profile.template)' is not implemented yet. No files were written." }
    $records = @{}
    foreach ($type in @('organizations', 'employment', 'engagements', 'accomplishments', 'projects', 'skills', 'education', 'credentials', 'industries', 'additional')) {
        foreach ($record in $Data[$type]) { $records[$record.id] = $record }
    }
    # Fail closed if a selected collection would otherwise silently disappear.
    foreach ($type in $Profile.content.Keys) {
        if ($type -eq 'accomplishments') { continue }
        if ($Profile.content[$type].Count -gt 0 -and $type -cnotin $Profile.presentation.sectionOrder) {
            throw "Selected content.$type requires a '$type' section in the standard template."
        }
    }
    $summary = if ($null -eq $Profile.summaryVariant) { $Data.person.summary } else { $Data.person.summaryVariants[$Profile.summaryVariant] }
    $person = [ordered]@{
        name = $Data.person.name; headline = $Data.person.headline; location = $Data.person.location
        email = $Data.person.email; telephone = $Data.person.telephone; website = $Data.person.website
        links = @($Data.person.links | ForEach-Object { [ordered]@{ label = $_.label; url = $_.url } })
    }
    $owners = @{}
    foreach ($id in $Profile.content.accomplishments) {
        if ('accomplishments' -cin $Profile.presentation.sectionOrder) { $owners[$id] = 'accomplishments'; continue }
        $record = $records[$id]
        # A dedicated engagement or project takes priority over its employer.
        # Thus upstream contributions stay distinct from employment bullets.
        foreach ($pair in @(@('engagements', 'engagementIds'), @('projects', 'projectIds'), @('employment', 'employmentIds'))) {
            foreach ($parentId in $Profile.content[$pair[0]]) {
                if (-not $owners.ContainsKey($id) -and $parentId -cin $record[$pair[1]]) { $owners[$id] = $parentId }
            }
        }
        if (-not $owners.ContainsKey($id)) { throw "Accomplishment '$id' has no rendered parent." }
    }

    function Get-AccomplishmentItems([string] $Owner) {
        foreach ($id in $Profile.content.accomplishments) {
            if ($owners[$id] -cne $Owner) { continue }
            $record = $records[$id]
            $statement = if ($Profile.wording.accomplishments.Contains($id)) { $record.variants[$Profile.wording.accomplishments[$id]] } else { $record.statement }
            [ordered]@{ id = $id; text = $statement }
        }
    }
    function Get-SelectedSummary($Record, [string] $Fallback = '') {
        if ($Profile.wording.summaries.Contains($Record.id)) { return $Record.summaryVariants[$Profile.wording.summaries[$Record.id]] }
        if ($Record.Contains('summary')) { return $Record.summary }
        return $Fallback
    }

    $sectionTitles = @{
        summary = 'Professional summary'; skills = 'Technical strengths'; employment = 'Experience'
        engagements = 'Selected engagements'; accomplishments = 'Selected accomplishments'
        projects = 'Projects & open source'; education = 'Education'; credentials = 'Training & credentials'
        industries = 'Industry experience'; additional = 'Additional experience'
    }
    $sections = [System.Collections.Generic.List[object]]::new()
    foreach ($sectionId in $Profile.presentation.sectionOrder) {
        if (-not $sectionTitles.ContainsKey($sectionId)) { throw "Unsupported standard section '$sectionId'." }
        if ($sectionId -eq 'summary') {
            $sections.Add([ordered]@{ id = 'summary'; title = $sectionTitles.summary; text = $summary; items = @(); pageBreakBefore = ('summary' -cin $Profile.presentation.pageBreakBefore) })
            continue
        }
        if ($Profile.content[$sectionId].Count -eq 0) { continue }
        $items = [System.Collections.Generic.List[object]]::new()
        foreach ($id in $Profile.content[$sectionId]) {
            $record = $records[$id]
            switch ($sectionId) {
                'skills' {
                    $groups = @()
                    if (@($record.categories | Where-Object { $_ -in @('language', 'development', 'framework', 'web', 'database') }).Count) { $groups += 'development' }
                    if (@($record.categories | Where-Object { $_ -in @('discipline', 'environment', 'operations', 'cloud', 'integration') }).Count) { $groups += 'systems' }
                    if ('professional' -cin $record.categories) { $groups += 'leadership' }
                    if ($groups.Count -eq 0) { $groups = @('development') }
                    $item = [ordered]@{ id = $id; name = $record.name; groups = $groups; emphasized = ($id -cin $Profile.presentation.emphasizedSkills) }
                    # Exposure descriptions are factual qualifiers, not editorial
                    # metadata. Preserve them whenever their skill is selected.
                    if ($record.Contains('description')) { $item.description = $record.description }
                    $items.Add($item)
                }
                'employment' {
                    $names = @($records[$record.organizationId].name)
                    $notes = @()
                    $previousName = $names[0]
                    foreach ($transition in $record.transitions) {
                        $nextName = $records[$transition.organizationId].name
                        $names += $nextName
                        $verb = if ($transition.type -eq 'acquisition') { 'acquired by' } else { 'renamed to' }
                        $notes += "$previousName $verb $nextName in $(Format-ResumeDate $transition.date)."
                        $previousName = $nextName
                    }
                    $items.Add([ordered]@{
                        id = $id; heading = ($names -join ' / '); subtitle = $record.title; dateLabel = (Format-ResumeRange $record.dates)
                        current = ($record.dates.state -eq 'ongoing'); organizationName = $previousName
                        notes = $notes; summary = (Get-SelectedSummary $record); responsibilities = @($record.responsibilities)
                        technicalScope = $record.technicalScope; accomplishments = @(Get-AccomplishmentItems $id)
                    })
                }
                'engagements' {
                    $job = $records[$record.employmentId]
                    $items.Add([ordered]@{
                        id = $id; heading = $record.name; subtitle = "$($record.role) · $($records[$job.organizationId].name)"
                        dateLabel = (Format-ResumeRange $record.dates); summary = (Get-SelectedSummary $record)
                        notes = @($record.businessContext); responsibilities = @($record.responsibilities)
                        accomplishments = @(Get-AccomplishmentItems $id)
                    })
                }
                'accomplishments' {
                    $items.Add(@(Get-AccomplishmentItems 'accomplishments' | Where-Object { $_.id -ceq $id })[0])
                }
                'projects' {
                    $item = [ordered]@{ id = $id; heading = $record.name; summary = (Get-SelectedSummary $record $record.description); accomplishments = @(Get-AccomplishmentItems $id) }
                    if ($record.Contains('url')) { $item.url = $record.url }
                    if ($record.Contains('dates')) { $item.dateLabel = Format-ResumeRange $record.dates }
                    $items.Add($item)
                }
                'education' {
                    $items.Add([ordered]@{
                        id = $id; heading = "$($record.degree) in $($record.field)"; subtitle = $record.institution
                        dateLabel = (Format-ResumeDate $record.completionDate); summary = (Get-SelectedSummary $record $(if ($record.coursework.Count) { 'Relevant coursework: ' + ($record.coursework -join ', ') + '.' } else { '' }))
                    })
                }
                'credentials' {
                    $typeNames = @{ 'course-completion' = 'Course completion'; coursework = 'Coursework'; training = 'Training'; certification = 'Certification' }
                    $notes = @($typeNames[$record.type])
                    if ($record.Contains('ceu')) { $notes += "$($record.ceu) CEUs" }
                    $item = [ordered]@{ id = $id; heading = $record.name; subtitle = $record.issuer; summary = (Get-SelectedSummary $record $record.description); notes = @($notes -join ' · ') }
                    if ($record.Contains('completionDate')) { $item.dateLabel = 'Completed ' + (Format-ResumeDate $record.completionDate) }
                    $item.credentialCategory = $typeNames[$record.type]
                    $items.Add($item)
                }
                'industries' { $items.Add([ordered]@{ id = $id; heading = $record.name }) }
                'additional' {
                    $item = [ordered]@{ id = $id; heading = $record.name; summary = $record.description }
                    if ($record.Contains('dates')) { $item.dateLabel = Format-ResumeRange $record.dates }
                    if ($record.Contains('url')) { $item.url = $record.url }
                    $items.Add($item)
                }
            }
        }
        $sections.Add([ordered]@{ id = $sectionId; title = $sectionTitles[$sectionId]; items = @($items); pageBreakBefore = ($sectionId -cin $Profile.presentation.pageBreakBefore) })
    }
    # This explicit projection is the contract shared by HTML and future DOCX.
    # No publication flags, source notes, unknown assessments, or unselected
    # entities are copied into browser artifacts.
    return [ordered]@{
        version = 1; profile = $Profile.id; template = $Profile.template; person = $person
        presentation = [ordered]@{
            pageSize = $Profile.presentation.pageSize; targetPages = $Profile.presentation.targetPages
            fontFamily = $Profile.presentation.fontFamily; fontSizePt = $Profile.presentation.fontSizePt
            marginInches = $Profile.presentation.marginInches
        }
        sections = @($sections)
    }
}

function ConvertTo-ResumeSectionsHtml($Document) {
    $html = [System.Text.StringBuilder]::new()
    foreach ($section in $Document.sections) {
        $breakClass = if ($section.pageBreakBefore) { ' resume-page-break' } else { '' }
        $null = $html.AppendLine("<section class=`"resume-section$breakClass`" id=`"section-$($section.id)`" aria-labelledby=`"heading-$($section.id)`">")
        $null = $html.AppendLine("<h2 id=`"heading-$($section.id)`">$(ConvertTo-ResumeHtmlText $section.title)</h2>")
        if ($section.id -eq 'summary') {
            $null = $html.AppendLine("<p class=`"resume-summary`">$(ConvertTo-ResumeHtmlText $section.text)</p>")
        }
        elseif ($section.id -eq 'skills') {
            $null = $html.AppendLine('<fieldset class="resume-skills"><legend class="resume-visually-hidden">Filter technical strengths</legend>')
            foreach ($group in @('all', 'development', 'systems', 'leadership')) {
                $labels = @{ all = 'All strengths'; development = 'Development'; systems = 'Systems & platforms'; leadership = 'Technical leadership' }
                $checked = if ($group -eq 'all') { ' checked="checked"' } else { '' }
                $null = $html.AppendLine("<input class=`"resume-filter resume-visually-hidden`" type=`"radio`" name=`"$($Document.profile)-skill-filter`" value=`"$group`" id=`"filter-$group`"$checked /><label class=`"resume-filter-label`" for=`"filter-$group`">$(ConvertTo-ResumeHtmlText $labels[$group])</label>")
            }
            $null = $html.AppendLine('<ul class="resume-skill-list">')
            foreach ($item in $section.items) {
                $name = ConvertTo-ResumeHtmlText $item.name
                if ($item.emphasized) { $name = "<strong>$name</strong>" }
                $description = if ($item.Contains('description')) { "<span class=`"resume-skill-note`">$(ConvertTo-ResumeHtmlText $item.description)</span>" } else { '' }
                $classes = @($item.groups | ForEach-Object { "resume-skill-$_" }) -join ' '
                $null = $html.AppendLine("<li id=`"$($item.id)`" class=`"resume-skill $classes`">$name$description</li>")
            }
            $null = $html.AppendLine('</ul></fieldset>')
        }
        elseif ($section.id -eq 'accomplishments') {
            $null = $html.AppendLine('<ul class="resume-bullets">')
            foreach ($item in $section.items) { $null = $html.AppendLine("<li id=`"$($item.id)`">$(ConvertTo-ResumeHtmlText $item.text)</li>") }
            $null = $html.AppendLine('</ul>')
        }
        else {
            foreach ($item in $section.items) {
                $long = if ($item.Contains('accomplishments') -and $item.accomplishments.Count -gt 4) { ' resume-entry-long' } else { '' }
                $null = $html.AppendLine("<article class=`"resume-entry$long`" id=`"$($item.id)`">")
                $null = $html.AppendLine('<header class="resume-entry-header"><div>')
                $heading = ConvertTo-ResumeHtmlText $item.heading
                if ($item.Contains('url')) { $heading = "<a href=`"$(ConvertTo-ResumeHtmlText $item.url)`">$heading</a>" }
                $null = $html.AppendLine("<h3>$heading</h3>")
                if ($item.Contains('subtitle')) { $null = $html.AppendLine("<p class=`"resume-role`">$(ConvertTo-ResumeHtmlText $item.subtitle)</p>") }
                $null = $html.AppendLine('</div>')
                if ($item.Contains('dateLabel') -and $item.dateLabel) { $null = $html.AppendLine("<p class=`"resume-date`">$(ConvertTo-ResumeHtmlText $item.dateLabel)</p>") }
                $null = $html.AppendLine('</header>')
                if ($item.Contains('notes')) {
                    foreach ($note in $item.notes) { $null = $html.AppendLine("<p class=`"resume-note`">$(ConvertTo-ResumeHtmlText $note)</p>") }
                }
                if ($item.Contains('summary') -and $item.summary) { $null = $html.AppendLine("<p>$(ConvertTo-ResumeHtmlText $item.summary)</p>") }
                if ($item.Contains('responsibilities') -and $item.responsibilities.Count) {
                    $null = $html.AppendLine('<ul class="resume-bullets resume-responsibilities">')
                    foreach ($responsibility in $item.responsibilities) { $null = $html.AppendLine("<li>$(ConvertTo-ResumeHtmlText $responsibility)</li>") }
                    $null = $html.AppendLine('</ul>')
                }
                if ($item.Contains('accomplishments') -and $item.accomplishments.Count) {
                    $null = $html.AppendLine('<ul class="resume-bullets resume-accomplishments">')
                    foreach ($accomplishment in $item.accomplishments) { $null = $html.AppendLine("<li id=`"$($accomplishment.id)`">$(ConvertTo-ResumeHtmlText $accomplishment.text)</li>") }
                    $null = $html.AppendLine('</ul>')
                }
                if ($item.Contains('technicalScope')) { $null = $html.AppendLine("<p class=`"resume-scope`"><strong>Technical scope:</strong> $(ConvertTo-ResumeHtmlText $item.technicalScope)</p>") }
                $null = $html.AppendLine('</article>')
            }
        }
        $null = $html.AppendLine('</section>')
    }
    return $html.ToString()
}

function ConvertTo-ResumeJsonLd($Document) {
    # Deliberately small public projection. Do not invent dates for Schema.org
    # Date values or model historical employers as current worksFor relations.
    $person = [ordered]@{
        '@type' = 'Person'; '@id' = "$($Document.person.website.TrimEnd('/'))/#person"
        name = $Document.person.name; url = $Document.person.website
        email = $Document.person.email; telephone = $Document.person.telephone
        homeLocation = [ordered]@{ '@type' = 'Place'; name = $Document.person.location }
        sameAs = @($Document.person.links | ForEach-Object { $_.url })
    }
    $graph = [System.Collections.Generic.List[object]]::new()
    $credentials = [System.Collections.Generic.List[object]]::new()
    $graph.Add($person)
    foreach ($section in $Document.sections) {
        switch ($section.id) {
            'summary' { $person.description = $section.text }
            'skills' { $person.knowsAbout = @($section.items | ForEach-Object { $_.name }) }
            'employment' {
                $current = @($section.items | Where-Object { $_.current })
                if ($current.Count) {
                    $person.worksFor = @($current | ForEach-Object { [ordered]@{ '@type' = 'Organization'; name = $_.organizationName } })
                    $person.hasOccupation = @($current | ForEach-Object { [ordered]@{ '@type' = 'Occupation'; name = $_.subtitle; description = $_.summary } })
                }
            }
            'education' {
                $person.alumniOf = @($section.items | ForEach-Object { [ordered]@{ '@type' = 'CollegeOrUniversity'; name = $_.subtitle } })
                foreach ($item in $section.items) {
                    $credentials.Add([ordered]@{
                        '@type' = 'EducationalOccupationalCredential'; name = $item.heading; credentialCategory = 'Degree'
                        creator = [ordered]@{ '@type' = 'CollegeOrUniversity'; name = $item.subtitle }
                    })
                }
            }
            'credentials' {
                foreach ($item in $section.items) {
                    $credentials.Add([ordered]@{
                        '@type' = 'EducationalOccupationalCredential'; name = $item.heading; credentialCategory = $item.credentialCategory
                        description = "$($item.summary) $($item.notes -join ' ')."
                        creator = [ordered]@{ '@type' = 'Organization'; name = $item.subtitle }
                    })
                }
            }
            'projects' {
                foreach ($item in $section.items) {
                    $work = [ordered]@{ '@type' = 'CreativeWork'; name = $item.heading; description = $item.summary; contributor = [ordered]@{ '@id' = $person['@id'] } }
                    if ($item.Contains('url')) { $work.url = $item.url }
                    $graph.Add($work)
                }
            }
        }
    }
    if ($credentials.Count) { $person.hasCredential = @($credentials) }
    return [ordered]@{ '@context' = 'https://schema.org'; '@graph' = @($graph) }
}
