[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$AudioPath
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $AudioPath -PathType Leaf)) {
    throw "Audio file was not found: $AudioPath"
}

Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

$dispatcher = [System.Windows.Threading.Dispatcher]::CurrentDispatcher
$player = [System.Windows.Media.MediaPlayer]::new()
$script:playerExitCode = 1
$script:playerClosed = $false

function Stop-AudioPlayerLoop {
    if ($script:playerClosed) {
        return
    }
    $script:playerClosed = $true
    try { $player.Close() } catch { }
    try { $dispatcher.BeginInvokeShutdown([System.Windows.Threading.DispatcherPriority]::Normal) } catch { }
}

$player.add_MediaOpened({
    param($sender, $eventArgs)
    $sender.Play()
})
$player.add_MediaEnded({
    param($sender, $eventArgs)
    $script:playerExitCode = 0
    Stop-AudioPlayerLoop
})
$player.add_MediaFailed({
    param($sender, $eventArgs)
    $message = if ($eventArgs.ErrorException) { $eventArgs.ErrorException.Message } else { 'Windows MediaPlayer could not open the audio file.' }
    [Console]::Error.WriteLine($message)
    Stop-AudioPlayerLoop
})

try {
    $fullPath = (Resolve-Path -LiteralPath $AudioPath -ErrorAction Stop).Path
    $player.Open([Uri]::new($fullPath))
    [System.Windows.Threading.Dispatcher]::Run()
    exit $script:playerExitCode
} finally {
    try { $player.Close() } catch { }
    $player = $null
}
