# Generates assets\icon.ico (multi-size) and assets\icon.png from code.
# Run:  powershell -ExecutionPolicy Bypass -File tools\make-icon.ps1
Add-Type -AssemblyName System.Drawing

$root = Split-Path $PSScriptRoot -Parent
$assets = Join-Path $root 'assets'
New-Item -ItemType Directory -Force $assets | Out-Null

function RoundRect([single]$x, [single]$y, [single]$w, [single]$h, [single]$r) {
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = [Math]::Min($r * 2, [Math]::Min($w, $h))
    $p.AddArc($x, $y, $d, $d, 180, 90)
    $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
    $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $p.CloseFigure()
    return $p
}

function Render([int]$s) {
    $bmp = New-Object System.Drawing.Bitmap($s, $s, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $g.Clear([System.Drawing.Color]::Transparent)

    # Background tile
    $bg = RoundRect 0 0 $s $s ($s * 0.22)
    $grad = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
        (New-Object System.Drawing.PointF(0, 0)), (New-Object System.Drawing.PointF($s, $s)),
        [System.Drawing.Color]::FromArgb(255, 79, 70, 229), [System.Drawing.Color]::FromArgb(255, 147, 51, 234))
    $g.FillPath($grad, $bg)

    $small = $s -le 24
    $cy = if ($small) { 0.5 } else { 0.58 }
    $trackH = if ($small) { 0.20 } else { 0.13 }

    # Track
    $track = RoundRect ($s * 0.10) ($s * ($cy - $trackH / 2)) ($s * 0.80) ($s * $trackH) ($s * $trackH / 2)
    $g.FillPath((New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(110, 255, 255, 255))), $track)

    # Selected segment
    $sel = RoundRect ($s * 0.32) ($s * ($cy - $trackH / 2)) ($s * 0.36) ($s * $trackH) ($s * $trackH / 2)
    $g.FillPath((New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 251, 191, 36))), $sel)

    # Handles
    $hw = if ($small) { 0.11 } else { 0.075 }
    $hh = if ($small) { 0.58 } else { 0.36 }
    $white = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::White)
    foreach ($hx in @(0.32, 0.68)) {
        $h = RoundRect ($s * ($hx - $hw / 2)) ($s * ($cy - $hh / 2)) ($s * $hw) ($s * $hh) ($s * $hw / 2)
        $g.FillPath($white, $h)
    }

    # Play triangle (omitted at tiny sizes)
    if (-not $small) {
        $t = [System.Drawing.PointF[]]@(
            (New-Object System.Drawing.PointF(($s * 0.43), ($s * 0.15))),
            (New-Object System.Drawing.PointF(($s * 0.43), ($s * 0.35))),
            (New-Object System.Drawing.PointF(($s * 0.60), ($s * 0.25))))
        $g.FillPolygon($white, $t)
    }
    $g.Dispose()
    return $bmp
}

function ToDib([System.Drawing.Bitmap]$b) {
    # Classic ICO image: BITMAPINFOHEADER + bottom-up BGRA pixels + 1-bit AND mask.
    $w = $b.Width; $h = $b.Height
    $rect = New-Object System.Drawing.Rectangle(0, 0, $w, $h)
    $data = $b.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $px = New-Object byte[] ($w * $h * 4)
    [System.Runtime.InteropServices.Marshal]::Copy($data.Scan0, $px, 0, $px.Length)
    $b.UnlockBits($data)
    $maskRow = [int]([Math]::Floor(($w + 31) / 32) * 4)
    $ms = New-Object System.IO.MemoryStream
    $bw = New-Object System.IO.BinaryWriter($ms)
    $bw.Write([uint32]40); $bw.Write([int32]$w); $bw.Write([int32]($h * 2))
    $bw.Write([uint16]1); $bw.Write([uint16]32); $bw.Write([uint32]0)
    $bw.Write([uint32]($px.Length + $maskRow * $h)); $bw.Write([int32]0); $bw.Write([int32]0)
    $bw.Write([uint32]0); $bw.Write([uint32]0)
    for ($y = $h - 1; $y -ge 0; $y--) { $bw.Write($px, $y * $w * 4, $w * 4) }
    $bw.Write((New-Object byte[] ($maskRow * $h)))
    return , $ms.ToArray()
}

$sizes = 16, 24, 32, 48, 64, 128, 256
$pngs = foreach ($s in $sizes) {
    $b = Render $s
    if ($s -eq 256) {
        $ms = New-Object System.IO.MemoryStream
        $b.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
        $b.Save((Join-Path $assets 'icon.png'), [System.Drawing.Imaging.ImageFormat]::Png)
        $bytes = $ms.ToArray()
    } else { $bytes = ToDib $b }
    $b.Dispose()
    , $bytes
}

# Assemble the .ico (DIB entries below 256px, PNG for 256px)
$out = New-Object System.IO.MemoryStream
$w = New-Object System.IO.BinaryWriter($out)
$w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
    $s = $sizes[$i]
    $w.Write([byte]($(if ($s -ge 256) { 0 } else { $s })))
    $w.Write([byte]($(if ($s -ge 256) { 0 } else { $s })))
    $w.Write([byte]0); $w.Write([byte]0)
    $w.Write([uint16]1); $w.Write([uint16]32)
    $w.Write([uint32]$pngs[$i].Length); $w.Write([uint32]$offset)
    $offset += $pngs[$i].Length
}
foreach ($p in $pngs) { $w.Write($p) }
[System.IO.File]::WriteAllBytes((Join-Path $assets 'icon.ico'), $out.ToArray())
"Wrote $assets\icon.ico and icon.png"
