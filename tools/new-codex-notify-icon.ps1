#Requires -Version 7.0
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateScript({ Test-Path -LiteralPath $_ -PathType Leaf })]
    [string]$ReferencePath,

    [Parameter(Mandatory)]
    [string]$OutputPath
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

function New-RoundedRectanglePath {
    param(
        [int]$Width,
        [int]$Height,
        [int]$Radius
    )

    $path = [System.Drawing.Drawing2D.GraphicsPath]::new()
    $diameter = $Radius * 2
    $path.AddArc(0, 0, $diameter, $diameter, 180, 90)
    $path.AddArc($Width - $diameter, 0, $diameter, $diameter, 270, 90)
    $path.AddArc($Width - $diameter, $Height - $diameter, $diameter, $diameter, 0, 90)
    $path.AddArc(0, $Height - $diameter, $diameter, $diameter, 90, 90)
    $path.CloseFigure()
    return $path
}

function New-LogoMask {
    param([System.Drawing.Bitmap]$Source)

    $mask = [System.Drawing.Bitmap]::new(
        $Source.Width,
        $Source.Height,
        [System.Drawing.Imaging.PixelFormat]::Format32bppArgb
    )

    for ($y = 0; $y -lt $Source.Height; $y++) {
        for ($x = 0; $x -lt $Source.Width; $x++) {
            $pixel = $Source.GetPixel($x, $y)
            $luminance = (0.299 * $pixel.R) + (0.587 * $pixel.G) + (0.114 * $pixel.B)
            $alpha = [int][Math]::Round(([Math]::Max(0, 232 - $luminance)) * 3.2)
            $insideLogoBounds =
                ($x -ge [int]($Source.Width * 0.19)) -and
                ($x -le [int]($Source.Width * 0.83)) -and
                ($y -ge [int]($Source.Height * 0.18)) -and
                ($y -le [int]($Source.Height * 0.84))
            if ($pixel.A -eq 0 -or -not $insideLogoBounds) {
                $alpha = 0
            }
            $alpha = [Math]::Min(255, $alpha)
            $mask.SetPixel($x, $y, [System.Drawing.Color]::FromArgb($alpha, 255, 255, 255))
        }
    }

    return $mask
}

function New-IconPng {
    param(
        [System.Drawing.Bitmap]$LogoMask,
        [int]$Size
    )

    $bitmap = [System.Drawing.Bitmap]::new(
        $Size,
        $Size,
        [System.Drawing.Imaging.PixelFormat]::Format32bppArgb
    )
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $graphics.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceOver

    $backgroundBrush = [System.Drawing.SolidBrush]::new([System.Drawing.Color]::FromArgb(255, 23, 42, 58))
    $backgroundPath = New-RoundedRectanglePath -Width $Size -Height $Size -Radius ([Math]::Max(2, [int]($Size * 0.18)))
    $graphics.FillPath($backgroundBrush, $backgroundPath)

    $destination = [System.Drawing.Rectangle]::new(0, 0, $Size, $Size)
    $graphics.DrawImage($LogoMask, $destination, 0, 0, $LogoMask.Width, $LogoMask.Height, [System.Drawing.GraphicsUnit]::Pixel)

    $dotDiameter = [Math]::Max(2, [int]($Size * 0.105))
    $dotX = [int]($Size * 0.775)
    $dotY = [int]($Size * 0.095)
    $dotBrush = [System.Drawing.SolidBrush]::new([System.Drawing.Color]::FromArgb(255, 141, 232, 194))
    $graphics.FillEllipse($dotBrush, $dotX, $dotY, $dotDiameter, $dotDiameter)

    $graphics.Dispose()
    $backgroundBrush.Dispose()
    $backgroundPath.Dispose()
    $dotBrush.Dispose()

    $stream = [System.IO.MemoryStream]::new()
    $bitmap.Save($stream, [System.Drawing.Imaging.ImageFormat]::Png)
    $pngBytes = $stream.ToArray()
    $stream.Dispose()
    $bitmap.Dispose()
    return ,$pngBytes
}

$source = [System.Drawing.Bitmap]::new($ReferencePath)
$logoMask = New-LogoMask -Source $source
$sizes = @(16, 24, 32, 48, 64, 128, 256)
$frames = @(
    foreach ($size in $sizes) {
        [pscustomobject]@{ Size = $size; Bytes = (New-IconPng -LogoMask $logoMask -Size $size) }
    }
)

$source.Dispose()
$logoMask.Dispose()

$outputDirectory = Split-Path -Parent $OutputPath
if (-not [string]::IsNullOrWhiteSpace($outputDirectory)) {
    New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
}

$stream = [System.IO.File]::Open($OutputPath, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write)
$writer = [System.IO.BinaryWriter]::new($stream)
$writer.Write([uint16]0)
$writer.Write([uint16]1)
$writer.Write([uint16]$frames.Count)

$offset = 6 + (16 * $frames.Count)
foreach ($frame in $frames) {
    $dimension = if ($frame.Size -ge 256) { 0 } else { $frame.Size }
    $writer.Write([byte]$dimension)
    $writer.Write([byte]$dimension)
    $writer.Write([byte]0)
    $writer.Write([byte]0)
    $writer.Write([uint16]1)
    $writer.Write([uint16]32)
    $writer.Write([uint32]$frame.Bytes.Length)
    $writer.Write([uint32]$offset)
    $offset += $frame.Bytes.Length
}

foreach ($frame in $frames) {
    $writer.Write($frame.Bytes)
}

$writer.Dispose()
$stream.Dispose()
Write-Host "Created icon: $OutputPath"
