# Resolve paths against the PowerShell working directory, including after Set-Location.
function Test-PrivateResumePath([string] $Path) {
    $root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../.private-resume'))
    $absolute = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $relative = [IO.Path]::GetRelativePath($root, $absolute)
    return -not [IO.Path]::IsPathRooted($relative) -and $relative -notmatch '^\.\.([\\/]|$)'
}

function Resolve-ResumeDataPath([string] $DataPath, [string[]] $ProfilePath) {
    if ($DataPath) { return (Resolve-Path -LiteralPath $DataPath).Path }
    if ($ProfilePath) {
        $private = @($ProfilePath | Where-Object { Test-PrivateResumePath $_ })
        if ($private.Count -eq $ProfilePath.Count) {
            return (Join-Path $PSScriptRoot '../.private-resume/data/resume.json')
        }
        if ($private.Count) { throw 'Validate public and private profiles separately.' }
    }
    return (Join-Path $PSScriptRoot '../data/resume.json')
}
