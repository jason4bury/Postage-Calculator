<#
.SYNOPSIS
    Draws Postage Calculator's icon: a white envelope with a stamp, on a solid rounded tile in the app's colour.

.DESCRIPTION
    Writes assets\Postage-Calculator.ico (16, 20, 24, 32, 40, 48, 64 and 256 pixels, each drawn at its
    own size so small ones stay sharp) and assets\Postage-Calculator.png (256 pixels, for the README and
    About box). The tile fills the whole square, so the taskbar icon is full size and solid. Run it again
    with -Colour when the app's colour changes ($script:AccentColour in src\Postage-Calculator.ps1).

.EXAMPLE
    .\tools\Make-Icon.ps1 -Colour '#C8102E'

.NOTES
    Copyright (c) 2026 Jason Rhodes - MIT licence (see LICENSE)
#>

#Requires -Version 5.1
[CmdletBinding()]
param(
    [ValidatePattern('^#[0-9A-Fa-f]{6}$')][string]$Colour = '#C8102E',
    [string]$OutDir
)

$ErrorActionPreference = 'Stop'
if (-not $OutDir) { $OutDir = Join-Path (Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)) 'assets' }
Add-Type -AssemblyName System.Drawing

function New-RoundRect([single]$X, [single]$Y, [single]$W, [single]$H, [single]$R) {
    $p = New-Object Drawing.Drawing2D.GraphicsPath
    if ($R -le 0.5) { $p.AddRectangle((New-Object Drawing.RectangleF $X, $Y, $W, $H)); return $p }
    $d = 2 * $R
    $p.AddArc($X, $Y, $d, $d, 180, 90); $p.AddArc($X + $W - $d, $Y, $d, $d, 270, 90)
    $p.AddArc($X + $W - $d, $Y + $H - $d, $d, $d, 0, 90); $p.AddArc($X, $Y + $H - $d, $d, $d, 90, 90); $p.CloseFigure()
    return $p
}

function New-IconImage([int]$Size) {
    $bmp = New-Object Drawing.Bitmap $Size, $Size, ([Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'; $g.InterpolationMode = 'HighQualityBicubic'; $g.PixelOffsetMode = 'HighQuality'
    $g.Clear([Drawing.Color]::Transparent)
    $s = [single]$Size
    $base = [Drawing.ColorTranslator]::FromHtml($Colour)
    $top  = [Drawing.Color]::FromArgb(255, [Math]::Min(255, $base.R + 28), [Math]::Min(255, $base.G + 28), [Math]::Min(255, $base.B + 28))
    $dark = [Drawing.Color]::FromArgb(255, [int]($base.R * 0.62), [int]($base.G * 0.62), [int]($base.B * 0.62))

    # The tile: the whole square, rounded corners (less rounded when tiny, so the corners stay filled).
    $r = if ($Size -le 24) { $s * 0.16 } else { $s * 0.2 }
    $tile = New-RoundRect 0 0 $s $s $r
    $brush = New-Object Drawing.Drawing2D.LinearGradientBrush (New-Object Drawing.RectangleF 0, 0, $s, $s), $top, $base, 90.0
    $g.FillPath($brush, $tile)

    # The envelope: white, nearly the tile's full width.
    $ex = $s * 0.10; $ey = $s * 0.22; $ew = $s * 0.80; $eh = $s * 0.56
    if ($Size -le 20) { $ex = $s * 0.06; $ew = $s * 0.88; $ey = $s * 0.19; $eh = $s * 0.62 }
    $env = New-RoundRect $ex $ey $ew $eh ([single][Math]::Max(0, $s * 0.04))
    $g.FillPath([Drawing.Brushes]::White, $env)

    # The flap: a V from the top corners to the middle, in the dark shade.
    $pw = [single][Math]::Max(1.2, $s * 0.055)
    $pen = New-Object Drawing.Pen $dark, $pw
    $pen.LineJoin = 'Round'; $pen.StartCap = 'Round'; $pen.EndCap = 'Round'
    $in = $pw * 0.9
    $pts = [Drawing.PointF[]]@((New-Object Drawing.PointF ($ex + $in), ($ey + $in)), (New-Object Drawing.PointF ($ex + $ew / 2), ($ey + $eh * 0.56)), (New-Object Drawing.PointF ($ex + $ew - $in), ($ey + $in)))
    $g.DrawLines($pen, $pts)

    # The stamp: top right of the envelope, in the app's colour, with a white edge (perforated when big enough).
    $sw = $s * 0.24; $sh = $s * 0.27
    if ($Size -le 20) { $sw = $s * 0.30; $sh = $s * 0.32 }
    $sx = $ex + $ew - $sw - $s * 0.05; $sy = $ey + $s * 0.05
    if ($Size -le 20) { $sx = $ex + $ew - $sw - 1; $sy = $ey + 1 }
    $edge = [single][Math]::Max(1, $s * 0.025)
    $g.FillRectangle([Drawing.Brushes]::White, $sx - $edge, $sy - $edge, $sw + 2 * $edge, $sh + 2 * $edge)
    $g.FillRectangle((New-Object Drawing.SolidBrush $base), $sx, $sy, $sw, $sh)
    if ($Size -ge 40) {
        # Perforations: small white bites round the stamp's edge.
        $dot = $s * 0.03; $n = 5
        for ($i = 0; $i -le $n; $i++) {
            $fx = $sx + $sw * $i / $n; $fy = $sy + $sh * $i / $n
            foreach ($c in @(@($fx, $sy), @($fx, ($sy + $sh)), @($sx, $fy), @(($sx + $sw), $fy))) {
                $g.FillEllipse([Drawing.Brushes]::White, [single]($c[0] - $dot / 2), [single]($c[1] - $dot / 2), [single]$dot, [single]$dot)
            }
        }
        # A white crown-like mark inside: a simple circle.
        $cr = $sw * 0.22
        $g.FillEllipse([Drawing.Brushes]::White, [single]($sx + $sw / 2 - $cr), [single]($sy + $sh / 2 - $cr), [single](2 * $cr), [single](2 * $cr))
    }
    $g.Dispose()
    return $bmp
}

$sizes = 16, 20, 24, 32, 40, 48, 64, 256
$pngs = foreach ($sz in $sizes) {
    $img = New-IconImage $sz
    $ms = New-Object IO.MemoryStream
    $img.Save($ms, [Drawing.Imaging.ImageFormat]::Png)
    if ($sz -eq 256) { $img.Save((Join-Path $OutDir 'Postage-Calculator.png'), [Drawing.Imaging.ImageFormat]::Png) }
    $img.Dispose()
    , $ms.ToArray()
}
# An .ico with a PNG for every size (Windows Vista and later read these).
$out = New-Object IO.MemoryStream
$bw = New-Object IO.BinaryWriter $out
$bw.Write([uint16]0); $bw.Write([uint16]1); $bw.Write([uint16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
    $sz = $sizes[$i]; $len = $pngs[$i].Length
    $bw.Write([byte]($sz % 256)); $bw.Write([byte]($sz % 256)); $bw.Write([byte]0); $bw.Write([byte]0)
    $bw.Write([uint16]1); $bw.Write([uint16]32); $bw.Write([uint32]$len); $bw.Write([uint32]$offset)
    $offset += $len
}
foreach ($pn in $pngs) { $bw.Write($pn) }
$bw.Flush()
[IO.File]::WriteAllBytes((Join-Path $OutDir 'Postage-Calculator.ico'), $out.ToArray())
Write-Output "Postage-Calculator.ico ($($sizes -join ', ') px) and Postage-Calculator.png in $OutDir, colour $Colour"
