# Assertions for already-generated documents and browser downloads.
function Assert-ResumePdfData([string] $PdfPath, [string] $JsonPath) {
    Initialize-ResumePdf
    $pdfArgument = ConvertTo-Json -InputObject ([Convert]::ToBase64String([IO.File]::ReadAllBytes([IO.Path]::GetFullPath($PdfPath)))) -Compress
    $actual = Invoke-BrowserExpression "ResumePdf.inspect($pdfArgument)"
    $expected = [IO.File]::ReadAllText([IO.Path]::GetFullPath($JsonPath))
    Assert-Browser ($actual.json -ceq $expected -and $actual.name -eq 'resume.json' -and $actual.mimeType -eq 'application/json' -and $actual.relationship -eq 'Data') 'generated PDF contains the exact selected JSON attachment'
    return $actual.pages
}

function Wait-ResumeWordDownload([string] $DestinationPath, [string[]] $PreviousPaths = @()) {
    $folder = Split-Path $DestinationPath -Parent
    $download = $null
    for ($attempt = 0; $attempt -lt 100; $attempt++) {
        $download = Get-ChildItem -LiteralPath $folder -Filter 'sean_hanna_resume_full_*.docx' -File |
            Where-Object FullName -NotIn $PreviousPaths | Select-Object -First 1
        if ($download) { break }
        Start-Sleep -Milliseconds 100
    }
    Assert-Browser ($null -ne $download) 'Word download completes'
    Assert-Browser ($download.Name -match '^sean_hanna_resume_full_\d{8}T\d{6}Z( \(\d+\))?\.docx$') 'Word download uses an ISO 8601 UTC filename'
    Move-Item -LiteralPath $download.FullName -Destination $DestinationPath -Force
}

function Assert-ResumeWordData($Parts, [string] $JsonPath) {
    Assert-Browser ($Parts.ContainsKey('customXml/resume-data.xml')) 'Word contains the selected JSON in a custom XML part'
    [xml]$part = $Parts['customXml/resume-data.xml']
    $element = $part.DocumentElement
    Assert-Browser ($element.LocalName -eq 'resumeData' -and $element.NamespaceURI -eq 'urn:rsndev:resume:1' -and $element.GetAttribute('contentType') -eq 'application/json') 'Word resume data has a versioned namespace and JSON content type'
    $actual = $element.InnerText | ConvertFrom-Json -AsHashtable -Depth 100
    $expected = Get-Content -LiteralPath $JsonPath -Raw | ConvertFrom-Json -AsHashtable -Depth 100
    Assert-Browser (($actual | ConvertTo-Json -Depth 100 -Compress) -ceq ($expected | ConvertTo-Json -Depth 100 -Compress)) 'Word embedded data round-trips the entire selected profile without extra facts'
    Assert-Browser ($element.GetAttribute('profile') -ceq $expected.profile) 'Word embedded data identifies its profile'
    [xml]$rels = $Parts['word/_rels/document.xml.rels']
    $links = @($rels.DocumentElement.ChildNodes | Where-Object { $_.LocalName -eq 'Relationship' -and $_.GetAttribute('Type') -eq 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/customXml' -and $_.GetAttribute('Target') -eq '../customXml/resume-data.xml' })
    Assert-Browser ($links.Count -eq 1) 'Word document relates to the embedded data part'
    [xml]$properties = $Parts['customXml/resume-data-properties.xml']
    [xml]$partRels = $Parts['customXml/_rels/resume-data.xml.rels']
    Assert-Browser ($properties.DocumentElement.LocalName -eq 'datastoreItem' -and $partRels.DocumentElement.FirstChild.GetAttribute('Target') -eq 'resume-data-properties.xml') 'Word custom data has related datastore properties'
}
