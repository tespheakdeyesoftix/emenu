# Regenerate platform assets from the supplied logo. Requires Windows PowerShell
# or PowerShell on Windows (System.Drawing).
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$posRoot = Split-Path $PSScriptRoot -Parent
$logo = [System.Drawing.Image]::FromFile((Join-Path $posRoot 'assets/branding/pos_logo.png'))

function New-LogoPng([int]$Size, [double]$Scale = 1) {
    $bitmap = [System.Drawing.Bitmap]::new($Size, $Size)
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    $stream = [System.IO.MemoryStream]::new()
    try {
        $graphics.Clear([System.Drawing.Color]::FromArgb(17, 17, 17))
        $graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $inset = [single]($Size * (1 - $Scale) / 2)
        $edge = [single]($Size * $Scale)
        $graphics.DrawImage($logo, $inset, $inset, $edge, $edge)
        $bitmap.Save($stream, [System.Drawing.Imaging.ImageFormat]::Png)
        return ,$stream.ToArray()
    } finally {
        $stream.Dispose()
        $graphics.Dispose()
        $bitmap.Dispose()
    }
}

function Write-Logo([string]$RelativePath, [int]$Size, [double]$Scale = 1) {
    $target = Join-Path $posRoot $RelativePath
    [System.IO.Directory]::CreateDirectory((Split-Path $target -Parent)) | Out-Null
    [System.IO.File]::WriteAllBytes($target, (New-LogoPng $Size $Scale))
}

try {
    $densities = @{'mdpi' = 1; 'hdpi' = 1.5; 'xhdpi' = 2; 'xxhdpi' = 3; 'xxxhdpi' = 4}
    foreach ($density in $densities.GetEnumerator()) {
        $name = $density.Key
        $factor = $density.Value
        Write-Logo "android/app/src/main/res/mipmap-$name/ic_launcher.png" (48 * $factor)
        # Keep the full register silhouette inside Android's circular safe area.
        Write-Logo "android/app/src/main/res/drawable-$name/ic_launcher_foreground.png" (108 * $factor) 0.78
        Write-Logo "android/app/src/main/res/drawable-$name/splash_logo.png" (232 * $factor)
        Write-Logo "android/app/src/main/res/drawable-$name/splash_logo_android12.png" (288 * $factor) 0.78
    }

    $sizes = @(16, 20, 24, 32, 40, 48, 64, 128, 256)
    $images = @($sizes | ForEach-Object { ,(New-LogoPng $_) })
    $iconPath = Join-Path $posRoot 'windows/runner/resources/app_icon.ico'
    $writer = [System.IO.BinaryWriter]::new([System.IO.File]::Create($iconPath))
    try {
        $writer.Write([uint16]0)
        $writer.Write([uint16]1)
        $writer.Write([uint16]$sizes.Count)
        $offset = 6 + 16 * $sizes.Count
        for ($i = 0; $i -lt $sizes.Count; $i++) {
            $dimension = if ($sizes[$i] -eq 256) { 0 } else { $sizes[$i] }
            $writer.Write([byte]$dimension)
            $writer.Write([byte]$dimension)
            $writer.Write([byte]0)
            $writer.Write([byte]0)
            $writer.Write([uint16]1)
            $writer.Write([uint16]32)
            $writer.Write([uint32]$images[$i].Length)
            $writer.Write([uint32]$offset)
            $offset += $images[$i].Length
        }
        foreach ($bytes in $images) { $writer.Write([byte[]]$bytes) }
    } finally {
        $writer.Dispose()
    }
} finally {
    $logo.Dispose()
}
Write-Output 'Generated Windows icons and Android launcher/splash assets.'
