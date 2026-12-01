#Requires -Version 7.4
[CmdletBinding()]
param(
    [int] $Port = 8080,
    [string] $Root = (Split-Path $PSScriptRoot -Parent),
    [string] $ReadyFile
)

# Local preview only. Nginx remains the deployment server. Listen on loopback,
# accept only GET/HEAD, serve files inside Root, and never execute source files.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$rootPath = [IO.Path]::GetFullPath($Root).TrimEnd([IO.Path]::DirectorySeparatorChar)
$listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, $Port)
$mime = @{ '.html' = 'text/html; charset=utf-8'; '.css' = 'text/css; charset=utf-8'; '.js' = 'text/javascript; charset=utf-8'; '.json' = 'application/json; charset=utf-8'; '.svg' = 'image/svg+xml'; '.png' = 'image/png'; '.gif' = 'image/gif'; '.webp' = 'image/webp'; '.ttf' = 'font/ttf'; '.pdf' = 'application/pdf'; '.docx' = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document' }
try {
    $listener.Start()
    $url = "http://127.0.0.1:$($listener.LocalEndpoint.Port)/"
    if ($ReadyFile) { [IO.File]::WriteAllText([IO.Path]::GetFullPath($ReadyFile), $url) }
    Write-Host "Resume preview: $url (Ctrl+C to stop)"
    while ($true) {
        $client = $listener.AcceptTcpClient()
        try {
            $client.ReceiveTimeout = 5000
            $stream = $client.GetStream()
            $reader = [IO.StreamReader]::new($stream, [Text.Encoding]::ASCII, $false, 4096, $true)
            $line = $reader.ReadLine()
            if (-not $line) { continue }
            $request = $line.Split(' ')
            if ($request.Count -ne 3) { continue }
            $headerBytes = 0
            do { $header = $reader.ReadLine(); $headerBytes += $header.Length; if ($headerBytes -gt 16384) { throw 'Oversized headers.' } } while ($header)
            $status = '200 OK'; $extra = ''; $type = 'text/plain; charset=utf-8'; $body = [byte[]]::new(0)
            if ($request[0] -notin @('GET', 'HEAD')) { $status = '405 Method Not Allowed'; $extra = "Allow: GET, HEAD`r`n" }
            else {
                $route = [uri]::UnescapeDataString(($request[1] -split '\?', 2)[0])
                if ($route -eq '/resume/') { $status = '301 Moved Permanently'; $extra = "Location: /resume`r`n" }
                else {
                    if ($route -eq '/') { $route = '/index.html' }
                    if ($route -eq '/resume') { $route = '/resume.html' }
                    $relative = $route.TrimStart('/')
                    $path = [IO.Path]::GetFullPath((Join-Path $rootPath $relative))
                    $extension = [IO.Path]::GetExtension($path).ToLowerInvariant()
                    if (-not $path.StartsWith($rootPath + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase) -or
                        $relative -match '(^|[/\\])\.' -or -not $mime.ContainsKey($extension)) { $status = '403 Forbidden' }
                    elseif ($rootPath -ieq [IO.Path]::GetFullPath((Split-Path $PSScriptRoot -Parent)) -and
                        $relative -match '^(scripts/|docs/|resume/(data|templates|scripts|docs)(/|$))') { $status = '404 Not Found' }
                    elseif (-not (Test-Path -LiteralPath $path -PathType Leaf)) { $status = '404 Not Found' }
                    else { $body = [IO.File]::ReadAllBytes($path); $type = $mime[$extension] }
                }
            }
            $response = "HTTP/1.1 $status`r`nContent-Type: $type`r`nContent-Length: $($body.Length)`r`nCache-Control: no-store`r`nConnection: close`r`n$extra`r`n"
            $bytes = [Text.Encoding]::ASCII.GetBytes($response)
            $stream.Write($bytes)
            if ($request[0] -eq 'GET' -and $body.Length) { $stream.Write($body) }
            $stream.Flush()
        }
        catch { Write-Verbose "Preview request failed: $($_.Exception.Message)" }
        finally { $client.Dispose() }
    }
}
finally { $listener.Stop() }
