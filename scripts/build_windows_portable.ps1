param(
  [string]$PythonVersion = "3.11.9",
  [string]$PythonUrl = "",
  [string]$FfmpegUrl = "https://www.gyan.dev/ffmpeg/builds/ffmpeg-release-essentials.zip",
  [string]$CudaDllZipUrl = "",
  [switch]$SkipRuntimeDownload
)

$ErrorActionPreference = "Stop"

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$ClientDir = Join-Path $RepoRoot "apps\windows-client"
$TauriDir = Join-Path $ClientDir "src-tauri"
$ReleaseParent = Join-Path $RepoRoot "dist-portable"
$ReleaseRoot = Join-Path $ReleaseParent "AI-Audio-Windows-Portable"
$CacheDir = Join-Path $RepoRoot ".cache\portable"
$BuildId = (Get-Date -Format "yyyyMMdd-HHmmss") + "-" + [Guid]::NewGuid().ToString("N").Substring(0, 8)
$PortableRoot = if ($SkipRuntimeDownload) { $ReleaseRoot } else { Join-Path $CacheDir "stage-$BuildId" }
$PythonDir = Join-Path $PortableRoot "python"
$FfmpegDir = Join-Path $PortableRoot "ffmpeg"
$CudaDir = Join-Path $PortableRoot "cuda"

if (-not $PythonUrl) {
  $PythonZipName = "python-$PythonVersion-embed-amd64.zip"
  $PythonUrl = "https://www.python.org/ftp/python/$PythonVersion/$PythonZipName"
}

function Assert-ProjectPath([string]$Path) {
  $dir = [System.IO.DirectoryInfo]::new([System.IO.Path]::GetFullPath($Path))
  if (-not $dir.FullName.StartsWith($RepoRoot + "\", [StringComparison]::OrdinalIgnoreCase)) {
    throw "Path outside the project: $Path"
  }
  while ($dir.FullName -ne $RepoRoot) {
    if ($dir.Exists -and ($dir.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
      throw "Unexpected directory link: $($dir.FullName)"
    }
    $dir = $dir.Parent
  }
}

function Publish-PortableDirectory {
  Assert-ProjectPath $PortableRoot
  Assert-ProjectPath $ReleaseRoot
  New-Item -ItemType Directory -Force -Path $ReleaseParent | Out-Null
  $backupPath = $null
  if (Test-Path -LiteralPath $ReleaseRoot) {
    $backupParent = Join-Path $RepoRoot "dist-portable-backups"
    $backupPath = Join-Path $backupParent "AI-Audio-Windows-Portable-$BuildId"
    Assert-ProjectPath $backupPath
    New-Item -ItemType Directory -Force -Path $backupParent | Out-Null
    [IO.Directory]::Move($ReleaseRoot, $backupPath)
    Write-Host "Previous portable directory preserved at $backupPath"
  }
  try {
    [IO.Directory]::Move($PortableRoot, $ReleaseRoot)
  } catch {
    if ($backupPath -and -not (Test-Path -LiteralPath $ReleaseRoot)) {
      [IO.Directory]::Move($backupPath, $ReleaseRoot)
    }
    throw
  }
}

function Download-File([string]$Url, [string]$Target) {
  if (Test-Path $Target) {
    return
  }
  Write-Host "Downloading $Url"
  $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
  if ($curl) {
    & $curl.Source -L --retry 5 --retry-delay 5 --connect-timeout 30 -o $Target $Url
    if ($LASTEXITCODE -eq 0 -and (Test-Path $Target)) {
      return
    }
    Remove-Item -LiteralPath $Target -Force -ErrorAction SilentlyContinue
  }
  Invoke-WebRequest -Uri $Url -OutFile $Target
}

Write-Host "Building Tauri executable"
npm --workspace apps/windows-client run tauri -- build --no-bundle
if ($LASTEXITCODE -ne 0) { throw "Tauri build failed ($LASTEXITCODE)." }

Assert-ProjectPath $PortableRoot
New-Item -ItemType Directory -Force -Path $CacheDir | Out-Null
if ($SkipRuntimeDownload) {
  foreach ($name in @("engine", "scripts")) {
    $codeDir = Join-Path $PortableRoot $name
    Assert-ProjectPath $codeDir
    if (Test-Path -LiteralPath $codeDir) { Remove-Item -LiteralPath $codeDir -Recurse -Force }
  }
} else {
  New-Item -ItemType Directory -Path $PortableRoot | Out-Null
}
New-Item -ItemType Directory -Force -Path (Join-Path $PortableRoot "engine") | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $PortableRoot "scripts") | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $PortableRoot "models") | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $PortableRoot "output") | Out-Null

$ExeSource = Join-Path $TauriDir "target\release\ai-audio-windows-client.exe"
if (-not (Test-Path $ExeSource)) {
  throw "Tauri executable not found: $ExeSource"
}
Copy-Item $ExeSource (Join-Path $PortableRoot "AI Audio.exe") -Force
Copy-Item (Join-Path $RepoRoot "apps\local-engine\engine_cli.py") (Join-Path $PortableRoot "engine\engine_cli.py")
Copy-Item (Join-Path $RepoRoot "scripts\transcribe_course.py") (Join-Path $PortableRoot "scripts\transcribe_course.py")

if (-not $SkipRuntimeDownload) {
  $PythonZip = Join-Path $CacheDir (Split-Path $PythonUrl -Leaf)
  Download-File $PythonUrl $PythonZip
  Expand-Archive -LiteralPath $PythonZip -DestinationPath $PythonDir -Force

  $PthFile = Get-ChildItem -Path $PythonDir -Filter "python*._pth" | Select-Object -First 1
  if ($PthFile) {
    $PthContent = Get-Content -LiteralPath $PthFile.FullName
    $PthContent = $PthContent | ForEach-Object {
      if ($_ -eq "#import site") { "import site" } else { $_ }
    }
    Set-Content -LiteralPath $PthFile.FullName -Value $PthContent -Encoding ASCII
  }

  $GetPip = Join-Path $CacheDir "get-pip.py"
  Download-File "https://bootstrap.pypa.io/get-pip.py" $GetPip
  & (Join-Path $PythonDir "python.exe") $GetPip
  if ($LASTEXITCODE -ne 0) { throw "Portable pip bootstrap failed ($LASTEXITCODE)." }
  & (Join-Path $PythonDir "python.exe") -m pip install --upgrade pip
  if ($LASTEXITCODE -ne 0) { throw "Portable pip upgrade failed ($LASTEXITCODE)." }
  $EnginePackages = @("faster-whisper==1.2.1", "ctranslate2==4.7.1", "huggingface-hub==1.14.0")
  if (-not $CudaDllZipUrl) {
    $EnginePackages += @("nvidia-cublas-cu12==12.9.2.10", "nvidia-cudnn-cu12==9.24.0.43", "nvidia-cuda-nvrtc-cu12==12.9.86")
  }
  $WheelCache = Join-Path $RepoRoot "downloads\cuda-wheels"
  $PipOptions = @()
  if (Test-Path -LiteralPath $WheelCache) { $PipOptions += @("--find-links", $WheelCache) }
  & (Join-Path $PythonDir "python.exe") -m pip install @PipOptions @EnginePackages
  if ($LASTEXITCODE -ne 0) { throw "Portable engine dependency installation failed ($LASTEXITCODE)." }

  $FfmpegZip = Join-Path $CacheDir "ffmpeg-release-essentials.zip"
  $FfmpegExtract = Join-Path $PortableRoot ".ffmpeg-unpack"
  Download-File $FfmpegUrl $FfmpegZip
  Expand-Archive -LiteralPath $FfmpegZip -DestinationPath $FfmpegExtract -Force
  $BinDir = Get-ChildItem -Path $FfmpegExtract -Recurse -Directory -Filter "bin" | Select-Object -First 1
  if (-not $BinDir) {
    throw "ffmpeg bin directory not found after extracting $FfmpegZip"
  }
  New-Item -ItemType Directory -Force -Path (Join-Path $FfmpegDir "bin") | Out-Null
  Copy-Item (Join-Path $BinDir.FullName "ffmpeg.exe") (Join-Path $FfmpegDir "bin\ffmpeg.exe")
  Copy-Item (Join-Path $BinDir.FullName "ffprobe.exe") (Join-Path $FfmpegDir "bin\ffprobe.exe")
  Assert-ProjectPath $FfmpegExtract
  Remove-Item -LiteralPath $FfmpegExtract -Recurse -Force

  New-Item -ItemType Directory -Force -Path (Join-Path $CudaDir "bin") | Out-Null
  if ($CudaDllZipUrl) {
    $CudaZip = Join-Path $CacheDir (Split-Path $CudaDllZipUrl -Leaf)
    $CudaExtract = Join-Path $PortableRoot ".cuda-unpack"
    Download-File $CudaDllZipUrl $CudaZip
    Expand-Archive -LiteralPath $CudaZip -DestinationPath $CudaExtract -Force
    Get-ChildItem -Path $CudaExtract -Recurse -Filter "*.dll" | ForEach-Object {
      Copy-Item $_.FullName (Join-Path $CudaDir "bin")
    }
    Assert-ProjectPath $CudaExtract
    Remove-Item -LiteralPath $CudaExtract -Recurse -Force
  }
}

$Readme = @'
# AI Audio Windows Portable

双击 `AI Audio.exe` 启动。

首次使用请进入“模型管理”：

1. 选择或保留默认模型目录 `models\`。
2. 下载一个 ASR 模型，或手动把模型文件放入对应目录。
3. 回到“转写任务”选择视频并开始处理。

转写结果保存在 `output\` 下对应视频目录；复制或分享 `analysis\tutorial.md` 图文教程时，请一并保留同目录的 `analysis\images\` 截图文件夹。

模型文件不会随便携包内置，避免包体过大。
'@
Set-Content -LiteralPath (Join-Path $PortableRoot "README.txt") -Value $Readme -Encoding UTF8

if (-not $SkipRuntimeDownload) {
  Publish-PortableDirectory
}
Write-Host "Portable package created:"
Write-Host $ReleaseRoot
