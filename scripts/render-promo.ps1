# Render the SparkDrop video material packs.
#
#   powershell -ExecutionPolicy Bypass -File scripts/render-promo.ps1
#   powershell -ExecutionPolicy Bypass -File scripts/render-promo.ps1 -Pack demo
#   powershell -ExecutionPolicy Bypass -File scripts/render-promo.ps1 -Pack demo -SkipFrames
#
# Packs:
#   promo  docs/promo       6-scene 16:9 ad animatic, frames, cutouts, thumbnail
#   demo   docs/promo/demo  12-step 16:9 usage walkthrough (screenshots only)
#
# Requires Microsoft Edge (headless screenshots) and, for the MP4, ffmpeg on
# PATH. ImageMagick is optional: without it the 4K captures are copied as-is
# instead of being downscaled to 1920x1080.
param(
  [ValidateSet('promo', 'demo')]
  [string]$Pack = 'promo',
  [switch]$SkipFrames,
  [switch]$SkipCutouts,
  [switch]$SkipVideo,
  [int]$Scale = 2
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot

if ($Pack -eq 'demo') {
  $promo = Join-Path $root 'docs\promo\demo'
  $frameDir = Join-Path $promo 'frames'
  $cutoutDir = $null
  $videoName = 'SparkDrop-demo-1080p.mp4'
  $transition = 0.32
  $zoom = 1.02
  $work = Join-Path $env:TEMP 'sparkdrop-demo'
  $scenes = @(
    @{ N = 1; Name = '01-onboarding'; Duration = 6.0 },
    @{ N = 2; Name = '02-discovery'; Duration = 6.5 },
    @{ N = 3; Name = '03-pairing'; Duration = 7.0 },
    @{ N = 4; Name = '04-send'; Duration = 8.0 },
    @{ N = 5; Name = '05-receive'; Duration = 7.5 },
    @{ N = 6; Name = '06-transfers'; Duration = 8.0 },
    @{ N = 7; Name = '07-routes'; Duration = 8.0 },
    @{ N = 8; Name = '08-history'; Duration = 7.0 },
    @{ N = 9; Name = '09-devices'; Duration = 6.5 },
    @{ N = 10; Name = '10-diagnostics'; Duration = 6.0 },
    @{ N = 11; Name = '11-settings'; Duration = 7.0 },
    @{ N = 12; Name = '12-endcard'; Duration = 5.0 }
  )
} else {
  $promo = Join-Path $root 'docs\promo'
  $frameDir = Join-Path $promo 'frames'
  $cutoutDir = Join-Path $promo 'cutouts'
  $videoName = 'SparkDrop-promo-1080p.mp4'
  $transition = 0.6
  $zoom = 1.03
  $work = Join-Path $env:TEMP 'sparkdrop-promo'
  $scenes = @(
    @{ N = 1; Name = '01-hook'; Duration = 5.0 },
    @{ N = 2; Name = '02-discovery'; Duration = 5.0 },
    @{ N = 3; Name = '03-pairing'; Duration = 5.0 },
    @{ N = 4; Name = '04-transfer'; Duration = 6.0 },
    @{ N = 5; Name = '05-privacy'; Duration = 5.0 },
    @{ N = 6; Name = '06-endcard'; Duration = 5.0 }
  )
}

$raw = Join-Path $work 'raw'

function Resolve-Executable {
  param(
    [string[]]$Candidates,
    [string]$Name
  )
  foreach ($candidate in $Candidates) {
    if (Test-Path $candidate) { return $candidate }
  }
  $command = Get-Command $Name -ErrorAction SilentlyContinue
  if ($command) { return $command.Source }
  throw "$Name not found."
}

$edge = Resolve-Executable -Candidates @(
  "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe",
  "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe",
  "$env:LOCALAPPDATA\Microsoft\Edge\Application\msedge.exe"
) -Name 'msedge'

$magick = $null
try {
  $magick = Resolve-Executable -Candidates @(
    'C:\Program Files\ImageMagick-7.1.2-Q16-HDRI\magick.exe'
  ) -Name 'magick'
} catch { }

$ffmpeg = $null
if (-not $SkipVideo) {
  $ffmpeg = Resolve-Executable -Candidates @() -Name 'ffmpeg'
}

New-Item -ItemType Directory -Force $frameDir, $raw | Out-Null

function Get-FileUrl([string]$Path) {
  return ([System.Uri]::new($Path)).AbsoluteUri
}

function Invoke-Native {
  param(
    [string]$FilePath,
    [string[]]$ArgumentList
  )
  $previous = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  $errFile = Join-Path $env:TEMP 'sparkdrop-render-native.log'
  & $FilePath @ArgumentList 2>$errFile | Out-Null
  $code = $LASTEXITCODE
  $ErrorActionPreference = $previous
  if ($code -ne 0) {
    Write-Host ($ArgumentList -join ' ')
    Get-Content $errFile -ErrorAction SilentlyContinue | Select-Object -Last 16 | Write-Host
    throw "$FilePath failed with exit code $code"
  }
}

function Invoke-Capture {
  param(
    [string]$Url,
    [string]$Output,
    [string]$Size,
    [switch]$Transparent
  )
  $edgeArgs = @(
    '--headless=new',
    '--disable-gpu',
    '--hide-scrollbars',
    '--no-first-run',
    '--no-default-browser-check',
    '--disable-background-networking',
    "--force-device-scale-factor=$Scale",
    "--window-size=$Size",
    '--virtual-time-budget=5000',
    "--screenshot=$Output"
  )
  if ($Transparent) {
    $edgeArgs += '--default-background-color=00000000'
  }
  $edgeArgs += $Url
  Invoke-Native -FilePath $edge -ArgumentList $edgeArgs
  if (-not (Test-Path $Output)) {
    throw "Edge did not write $Output"
  }
}

if (-not $SkipFrames) {
  Write-Host "Rendering $Pack frames..."
  $indexHtml = Join-Path $promo 'index.html'
  foreach ($scene in $scenes) {
    $target = Join-Path $raw ("scene-{0}.png" -f $scene.N)
    $url = (Get-FileUrl $indexHtml) + "?capture=1&scene=$($scene.N)"
    Invoke-Capture -Url $url -Output $target -Size '1920,1080'
    $final = Join-Path $frameDir ("{0}.png" -f $scene.Name)
    if ($magick) {
      Invoke-Native -FilePath $magick -ArgumentList @($target, '-resize', '1920x1080!', '-strip', $final)
    } else {
      Copy-Item $target $final -Force
    }
    Write-Host "  frames/$($scene.Name).png"
  }

  if ($Pack -eq 'demo') {
    Write-Host '  (demo uses screenshots only: no cutouts, no thumbnail)'
  } else {
    $thumbTarget = Join-Path $raw 'thumbnail.png'
    Invoke-Capture -Url (Get-FileUrl (Join-Path $promo 'thumbnail.html')) -Output $thumbTarget -Size '1280,720'
    $thumbFinal = Join-Path $promo 'thumbnail-1280x720.png'
    if ($magick) {
      Invoke-Native -FilePath $magick -ArgumentList @($thumbTarget, '-resize', '1280x720!', '-strip', $thumbFinal)
    } else {
      Copy-Item $thumbTarget $thumbFinal -Force
    }
    Write-Host '  thumbnail-1280x720.png'
  }
}

if (-not $SkipCutouts -and $Pack -eq 'promo') {
  Write-Host 'Rendering transparent device cutouts...'
  $parts = @(
    @{ Name = 'desktop-home'; Size = '1220,900' },
    @{ Name = 'desktop-transfers'; Size = '1280,960' },
    @{ Name = 'phone-home'; Size = '520,980' },
    @{ Name = 'phone-pair'; Size = '560,1120' }
  )
  foreach ($part in $parts) {
    $target = Join-Path $raw ("part-{0}.png" -f $part.Name)
    $url = (Get-FileUrl (Join-Path $promo 'parts.html')) + "?part=$($part.Name)"
    Invoke-Capture -Url $url -Output $target -Size $part.Size -Transparent
    $final = Join-Path $cutoutDir ("{0}.png" -f $part.Name)
    if ($magick) {
      Invoke-Native -FilePath $magick -ArgumentList @($target, '-trim', '+repage', '-strip', $final)
    } else {
      Copy-Item $target $final -Force
    }
    Write-Host "  cutouts/$($part.Name).png"
  }
}

if (-not $SkipVideo) {
  Write-Host "Building $Pack 1080p30 video..."
  $clips = @()
  foreach ($scene in $scenes) {
    $clip = Join-Path $raw ("clip-{0}.mp4" -f $scene.N)
    $source = Join-Path $frameDir ("{0}.png" -f $scene.Name)
    $framesOut = [int]($scene.Duration * 30)
    $rate = (($zoom - 1.0) / $framesOut).ToString('0.000000', [System.Globalization.CultureInfo]::InvariantCulture)
    $vf = "scale=2400:1350:force_original_aspect_ratio=decrease,pad=2400:1350:(ow-iw)/2:(oh-ih)/2,zoompan=z='min(zoom+$rate,$zoom)':x='iw/2-(iw/zoom/2)':y='ih/2-(ih/zoom/2)':d=$($framesOut):s=1920x1080:fps=30,format=yuv420p"
    Invoke-Native -FilePath $ffmpeg -ArgumentList @('-y', '-i', $source, '-vf', $vf, '-an', '-c:v', 'libx264', '-preset', 'medium', '-crf', '17', '-movflags', '+faststart', '-t', "$($scene.Duration)", $clip)
    $clips += $clip
  }

  $inputs = @()
  foreach ($clip in $clips) { $inputs += @('-i', $clip) }

  $variants = @()
  $previous = '[0:v]'
  $offset = 0.0
  for ($i = 1; $i -lt $clips.Count; $i++) {
    $offset += $scenes[$i - 1].Duration - $transition
    $next = "[v$i]"
    $variants += "$previous[$i`:v]xfade=transition=fadeblack:duration=$transition`:offset=$($offset.ToString('0.0', [System.Globalization.CultureInfo]::InvariantCulture))$next"
    $previous = $next
  }

  $total = 0
  foreach ($scene in $scenes) { $total += $scene.Duration }
  $total = $total - ($transition * ($clips.Count - 1))
  $variants += "[v$($clips.Count - 1)]fade=t=in:st=0:d=0.4,fade=t=out:st=$($total - 0.6):d=0.6[vfinal]"
  $filter = $variants -join ';'

  $output = Join-Path $promo $videoName
  Invoke-Native -FilePath $ffmpeg -ArgumentList (@('-y') + $inputs + @('-filter_complex', $filter, '-map', '[vfinal]', '-r', '30', '-an', '-c:v', 'libx264', '-preset', 'slow', '-crf', '18', '-pix_fmt', 'yuv420p', '-movflags', '+faststart', $output))
  Write-Host "  $videoName ($([math]::Round((Get-Item $output).Length / 1MB, 1)) MB, $([math]::Round($total, 1)) s)"
}

Write-Host "Done. Materials are in $promo."
