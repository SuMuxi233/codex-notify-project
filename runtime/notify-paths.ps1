function Get-NotifyUserProfile {
    $profilePath = [Environment]::GetEnvironmentVariable('USERPROFILE')
    if ([string]::IsNullOrWhiteSpace($profilePath)) {
        return [string][Environment]::GetFolderPath('UserProfile')
    }
    return $profilePath
}

function Get-NotifyRoot {
    return Join-Path (Get-NotifyUserProfile) '.codex\notify'
}

function Get-FirstCommandPath {
    param([string[]]$Names)

    foreach ($name in $Names) {
        $command = Get-Command $name -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($command) {
            $path = if ($command.Path) { [string]$command.Path } else { [string]$command.Source }
            if (-not [string]::IsNullOrWhiteSpace($path) -and (Test-Path -LiteralPath $path)) {
                return $path
            }
        }
    }
    return ''
}

function Get-FirstExistingFile {
    param([string[]]$Paths)

    foreach ($path in $Paths) {
        if (-not [string]::IsNullOrWhiteSpace($path) -and (Test-Path -LiteralPath $path -PathType Leaf)) {
            return $path
        }
    }
    return ''
}

function Get-PythonPath {
    $commandPath = Get-FirstCommandPath -Names @('python.exe', 'python')
    if (-not [string]::IsNullOrWhiteSpace($commandPath)) {
        return $commandPath
    }

    $candidates = [System.Collections.Generic.List[string]]::new()
    foreach ($root in @(
        (Join-Path $env:LOCALAPPDATA 'Programs\Python'),
        (Join-Path $env:ProgramFiles 'Python'),
        (Join-Path ${env:ProgramFiles(x86)} 'Python')
    )) {
        if (-not (Test-Path -LiteralPath $root -PathType Container)) {
            continue
        }
        Get-ChildItem -LiteralPath $root -Directory -Filter 'Python*' -ErrorAction SilentlyContinue |
            Sort-Object Name -Descending |
            ForEach-Object { [void]$candidates.Add((Join-Path $_.FullName 'python.exe')) }
    }
    return Get-FirstExistingFile -Paths $candidates.ToArray()
}

function Get-FfplayPath {
    $commandPath = Get-FirstCommandPath -Names @('ffplay.exe', 'ffplay')
    if (-not [string]::IsNullOrWhiteSpace($commandPath)) {
        return $commandPath
    }

    $roots = @(
        (Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages'),
        (Join-Path $env:ProgramFiles 'ffmpeg'),
        (Join-Path $env:LOCALAPPDATA 'ffmpeg')
    )
    foreach ($root in $roots) {
        if (-not (Test-Path -LiteralPath $root -PathType Container)) {
            continue
        }
        $found = Get-ChildItem -LiteralPath $root -Filter 'ffplay.exe' -File -Recurse -ErrorAction SilentlyContinue |
            Select-Object -First 1
        if ($found) {
            return $found.FullName
        }
    }
    $fallbackPlayer = Join-Path $PSScriptRoot 'codex-audio-player.ps1'
    if (Test-Path -LiteralPath $fallbackPlayer -PathType Leaf) {
        return $fallbackPlayer
    }
    return ''
}

function Get-NativeHelperPath {
    $codexRoot = Join-Path (Get-NotifyUserProfile) 'AppData\Local\OpenAI\Codex\runtimes\cua_node'
    if (-not (Test-Path -LiteralPath $codexRoot -PathType Container)) {
        return ''
    }
    $found = Get-ChildItem -LiteralPath $codexRoot -Filter 'codex-computer-use.exe' -File -Recurse -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if ($found) {
        return $found.FullName
    }
    return ''
}

function Get-NotifyPathDefaults {
    if ($null -ne $script:notifyPathDefaultsCache) {
        return $script:notifyPathDefaultsCache
    }
    $script:notifyPathDefaultsCache = [ordered]@{
        nativeHelper = Get-NativeHelperPath
        edgeTtsPython = Get-PythonPath
        edgeTtsPlayer = Get-FfplayPath
    }
    return $script:notifyPathDefaultsCache
}

function Resolve-NotifyPath {
    param(
        [string]$ConfiguredPath,
        [ValidateSet('nativeHelper', 'edgeTtsPython', 'edgeTtsPlayer')]
        [string]$Kind
    )

    if (-not [string]::IsNullOrWhiteSpace($ConfiguredPath) -and (Test-Path -LiteralPath $ConfiguredPath -PathType Leaf)) {
        return $ConfiguredPath
    }
    $defaults = Get-NotifyPathDefaults
    return [string]$defaults[$Kind]
}
if (-not $script:notifyPathDefaultsCache) {
    $script:notifyPathDefaultsCache = $null
}
