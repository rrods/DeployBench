<#
.SYNOPSIS
    Disegna l'icona di DeployBench (nuvola bianca con freccia su un quadrato blu) e la salva come .ico
    con le dimensioni 16, 24, 32, 48, 64, 256 (frame PNG).
#>
param([Parameter(Mandatory)][string]$Path)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

function New-Frame([int]$s) {
    $bmp = New-Object System.Drawing.Bitmap $s, $s
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'; $g.Clear([System.Drawing.Color]::Transparent)
    $r = [math]::Max(2, [int]($s * 0.18)); $d = 2 * $r; $w = $s - 1
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    $p.AddArc(0, 0, $d, $d, 180, 90); $p.AddArc($w - $d, 0, $d, $d, 270, 90)
    $p.AddArc($w - $d, $w - $d, $d, $d, 0, 90); $p.AddArc(0, $w - $d, $d, $d, 90, 90); $p.CloseFigure()
    $br = New-Object System.Drawing.Drawing2D.LinearGradientBrush (New-Object System.Drawing.Point 0, 0), (New-Object System.Drawing.Point 0, $s), ([System.Drawing.Color]::FromArgb(0, 120, 212)), ([System.Drawing.Color]::FromArgb(0, 84, 166))
    $g.FillPath($br, $p)
    # nuvola
    $white = [System.Drawing.Brushes]::White
    $u = $s / 32.0
    $g.FillEllipse($white, [single](5 * $u), [single](13 * $u), [single](10 * $u), [single](10 * $u))
    $g.FillEllipse($white, [single](10 * $u), [single](7 * $u), [single](13 * $u), [single](13 * $u))
    $g.FillEllipse($white, [single](18 * $u), [single](12 * $u), [single](9 * $u), [single](9 * $u))
    $g.FillRectangle($white, [single](10 * $u), [single](16 * $u), [single](13 * $u), [single](7 * $u))
    # freccia verso il basso
    $blue = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(0, 100, 190))
    $g.FillRectangle($blue, [single](14.5 * $u), [single](11 * $u), [single](3 * $u), [single](7 * $u))
    $pts = [System.Drawing.PointF[]]@((New-Object System.Drawing.PointF ([single](11.5 * $u)), ([single](17 * $u))), (New-Object System.Drawing.PointF ([single](20.5 * $u)), ([single](17 * $u))), (New-Object System.Drawing.PointF ([single](16 * $u)), ([single](22 * $u))))
    $g.FillPolygon($blue, $pts)
    # chiavetta (base)
    $g.FillRectangle($white, [single](9 * $u), [single](25 * $u), [single](14 * $u), [single](2.5 * $u))
    $g.Dispose()
    $ms = New-Object IO.MemoryStream; $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
    , $ms.ToArray()
}

$sizes = 16, 24, 32, 48, 64, 256
$frames = New-Object System.Collections.Generic.List[byte[]]
foreach ($s in $sizes) { $frames.Add([byte[]](New-Frame $s)) }
New-Item -ItemType Directory -Force (Split-Path $Path) | Out-Null
$fs = [IO.File]::Create($Path); $bw = New-Object IO.BinaryWriter $fs
$bw.Write([uint16]0); $bw.Write([uint16]1); $bw.Write([uint16]$sizes.Count)
$off = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
    $s = $sizes[$i]; $b = if ($s -ge 256) { 0 } else { $s }
    $bw.Write([byte]$b); $bw.Write([byte]$b); $bw.Write([byte]0); $bw.Write([byte]0)
    $bw.Write([uint16]1); $bw.Write([uint16]32); $bw.Write([uint32]$frames[$i].Length); $bw.Write([uint32]$off)
    $off += $frames[$i].Length
}
foreach ($f in $frames) { $bw.Write($f) }
$bw.Close()
Write-Host "Icona creata: $Path"
