# Document generation helpers. Invoke-BrowserExpression is provided by the
# shared local Chromium session; no test runner is required.
function Initialize-ResumeWord {
    # Inject build dependencies into this local Chromium session only. Public
    # HTML never references them, and downloads use already-generated files.
    if (-not (Invoke-BrowserExpression '!!window.ResumeDocx')) {
        $library = Get-Content -LiteralPath (Join-Path $PSScriptRoot '../vendor/docx-9.16.2/index.iife.js') -Raw
        $helper = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'Resume.Word.js') -Raw
        $null = Invoke-BrowserExpression ($library + "`n" + $helper + "`ntrue")
    }
}

function Export-ResumeWord([string] $JsonPath, [string] $DestinationPath, [string] $RendererPath) {
    Initialize-ResumeWord
    if ($RendererPath) {
        $null = Invoke-BrowserExpression ((Get-Content -LiteralPath $RendererPath -Raw) + "`ntrue")
    }
    $json = [IO.File]::ReadAllText([IO.Path]::GetFullPath($JsonPath))
    $jsonArgument = ConvertTo-Json -InputObject $json -Compress -EscapeHandling EscapeHtml
    $result = Invoke-BrowserExpression @"
(async () => {
  const blob = await ResumeDocx.createBlob(JSON.parse($jsonArgument));
  return await new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(reader.result.split(',')[1]);
    reader.onerror = () => reject(new Error('Could not serialize Word export.'));
    reader.readAsDataURL(blob);
  });
})()
"@
    [IO.File]::WriteAllBytes([IO.Path]::GetFullPath($DestinationPath), [Convert]::FromBase64String($result))
}

function Initialize-ResumePdf {
    if (-not (Invoke-BrowserExpression '!!globalThis.ResumePdf')) {
        $library = Get-Content -LiteralPath (Join-Path $PSScriptRoot '../vendor/pdf-lib-1.17.1/pdf-lib.min.js') -Raw
        $helper = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'Resume.Pdf.js') -Raw
        $null = Invoke-BrowserExpression ($library + "`n" + $helper + "`ntrue")
    }
}

function Add-ResumePdfData([string] $PdfBase64, [string] $JsonPath) {
    Initialize-ResumePdf
    $json = [IO.File]::ReadAllText([IO.Path]::GetFullPath($JsonPath))
    # These are JavaScript string arguments over CDP, never shell interpolation.
    $pdfArgument = ConvertTo-Json -InputObject $PdfBase64 -Compress
    $jsonArgument = ConvertTo-Json -InputObject $json -Compress -EscapeHandling EscapeHtml
    $result = Invoke-BrowserExpression "ResumePdf.attach($pdfArgument, $jsonArgument)"
    return ,([Convert]::FromBase64String($result))
}

