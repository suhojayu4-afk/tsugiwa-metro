param([string]$Frames, [string]$FFmpeg="ffmpeg")
$ErrorActionPreference="Stop"
foreach($layer in @("", "stripe", "wire", "glass", "tube", "loop")){
  $rows=if ($layer -in "stripe","glass"){4}elseif ($layer -eq "loop"){3}else{6}
  $out="assets/art/train3d/depart$layer.webp"
  & $FFmpeg -loglevel error -y -i (Join-Path $Frames "${layer}%02d.png") -vf "format=rgba,tile=10x${rows}:color=black@0" -frames:v 1 -lossless 1 $out
  if ($LASTEXITCODE -ne 0){ throw "Failed to pack $out" }
}

