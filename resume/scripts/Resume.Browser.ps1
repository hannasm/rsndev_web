# Shared local Chromium lifecycle and DevTools transport for generation and tests.
function Start-ResumeBrowser([string] $BrowserPath, [string] $ArtifactDirectory) {
    if (-not $BrowserPath) {
        foreach ($candidate in @('C:\Program Files\Google\Chrome\Application\chrome.exe', 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe')) {
            if (Test-Path -LiteralPath $candidate) { $BrowserPath = $candidate; break }
        }
    }
    if (-not $BrowserPath -or -not (Test-Path -LiteralPath $BrowserPath)) { throw 'Supply -BrowserPath for an installed Chromium browser.' }
    $script:browserArtifactRoot = [IO.Path]::GetFullPath($ArtifactDirectory)
    $null = New-Item -ItemType Directory -Path $browserArtifactRoot -Force
    $script:browserProfile = Join-Path $browserArtifactRoot ('browser-' + [guid]::NewGuid().ToString('N'))
    $null = New-Item -ItemType Directory -Path $browserProfile
    $script:socket = [Net.WebSockets.ClientWebSocket]::new()
    $socket.Options.Proxy = $null
    $script:requestId = 0
    $script:browser = $null
    try {
        $arguments = @('--headless', '--disable-gpu', '--no-first-run', '--no-default-browser-check', '--disable-background-networking', '--remote-debugging-port=0', "--user-data-dir=`"$browserProfile`"", 'about:blank')
        $script:browser = Start-Process -FilePath $BrowserPath -ArgumentList $arguments -WindowStyle Hidden -PassThru -RedirectStandardError (Join-Path $browserProfile 'stderr.log')
        $portFile = Join-Path $browserProfile 'DevToolsActivePort'
        for ($attempt = 0; $attempt -lt 100 -and -not (Test-Path -LiteralPath $portFile); $attempt++) { Start-Sleep -Milliseconds 100 }
        if (-not (Test-Path -LiteralPath $portFile)) { throw "Browser did not expose DevTools; see $browserProfile/stderr.log." }
        $port = (Get-Content -LiteralPath $portFile)[0]
        $tabs = $null
        for ($attempt = 0; $attempt -lt 20; $attempt++) {
            try {
                $tabs = Invoke-RestMethod -Uri "http://127.0.0.1:$port/json/list" -TimeoutSec 2 -NoProxy
                break
            }
            catch { Start-Sleep -Milliseconds 100 }
        }
        if (-not $tabs) { throw 'Could not connect to the local browser DevTools endpoint.' }
        $tab = @($tabs | Where-Object type -eq 'page')[0]
        $null = $socket.ConnectAsync([uri]$tab.webSocketDebuggerUrl, [Threading.CancellationToken]::None).GetAwaiter().GetResult()
        $null = Send-DevTools 'Page.enable'
    } catch {
        Stop-ResumeBrowser
        throw
    }
}

function Stop-ResumeBrowser {
    if ($socket.State -eq [Net.WebSockets.WebSocketState]::Open) {
        try { $null = Send-DevTools 'Browser.close' } catch { }
    }
    if ($browser -and -not $browser.HasExited) {
        if (-not $browser.WaitForExit(5000)) { Stop-Process -Id $browser.Id -ErrorAction SilentlyContinue }
    }
    $socket.Dispose()
    if (Test-Path -LiteralPath (Join-Path $browserProfile 'stderr.log')) {
        Copy-Item -LiteralPath (Join-Path $browserProfile 'stderr.log') -Destination (Join-Path $browserArtifactRoot 'browser-stderr.log')
    }
    $resolvedProfile = [IO.Path]::GetFullPath($browserProfile)
    if ($resolvedProfile.StartsWith($browserArtifactRoot + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase) -and
        (Split-Path $resolvedProfile -Leaf).StartsWith('browser-')) {
        for ($attempt = 0; $attempt -lt 10 -and (Test-Path -LiteralPath $resolvedProfile); $attempt++) {
            Remove-Item -LiteralPath $resolvedProfile -Recurse -Force -ErrorAction SilentlyContinue
            if (Test-Path -LiteralPath $resolvedProfile) { Start-Sleep -Milliseconds 100 }
        }
    }
}

function Send-DevTools([string] $Method, [hashtable] $Parameters = @{}) {
    $script:requestId++
    $id = $script:requestId
    $json = @{ id = $id; method = $Method; params = $Parameters } | ConvertTo-Json -Depth 30 -Compress
    $bytes = [Text.Encoding]::UTF8.GetBytes($json)
    $timeout = [Threading.CancellationTokenSource]::new(15000)
    try {
        $null = $socket.SendAsync([ArraySegment[byte]]::new($bytes), [Net.WebSockets.WebSocketMessageType]::Text, $true, $timeout.Token).GetAwaiter().GetResult()
        while ($true) {
            $buffer = [byte[]]::new(65536)
            $message = [IO.MemoryStream]::new()
            try {
                do {
                    $received = $socket.ReceiveAsync([ArraySegment[byte]]::new($buffer), $timeout.Token).GetAwaiter().GetResult()
                    if ($received.MessageType -eq [Net.WebSockets.WebSocketMessageType]::Close) { throw 'Browser closed the DevTools connection.' }
                    $message.Write($buffer, 0, $received.Count)
                } until ($received.EndOfMessage)
                $response = [Text.Encoding]::UTF8.GetString($message.ToArray()) | ConvertFrom-Json -AsHashtable -Depth 100
            }
            finally { $message.Dispose() }
            if ($response.ContainsKey('id') -and $response.id -eq $id) {
                if ($response.ContainsKey('error')) { throw "$Method failed: $($response.error | ConvertTo-Json -Compress)" }
                return $response.result
            }
        }
    }
    catch { throw "DevTools ${Method}: $($_.Exception.Message)" }
    finally { $timeout.Dispose() }
}

function Invoke-BrowserExpression([string] $Expression) {
    $result = Send-DevTools 'Runtime.evaluate' @{ expression = $Expression; returnByValue = $true; awaitPromise = $true }
    if ($result.ContainsKey('exceptionDetails')) { throw ($result.exceptionDetails | ConvertTo-Json -Depth 10) }
    return $result.result.value
}

