param(
  [string]$PythonVersion = "3.11.9",
  [string]$PythonUrl = "",
  [string]$FfmpegUrl = "",
  [string]$FfmpegSha256 = "",
  [string]$FfmpegSourceArchive = "",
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
$NoticesDir = Join-Path $PortableRoot "THIRD_PARTY_NOTICES"

if ($FfmpegUrl -or $FfmpegSha256 -or $FfmpegSourceArchive) {
  if (-not $FfmpegUrl -or $FfmpegSha256 -notmatch '^[0-9a-f]{64}$' -or
      -not (Test-Path -LiteralPath $FfmpegSourceArchive -PathType Leaf)) {
    throw "Provide -FfmpegUrl, -FfmpegSha256 and a matching complete -FfmpegSourceArchive together."
  }
}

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
    $publishError = $_
    if ($backupPath -and -not (Test-Path -LiteralPath $ReleaseRoot)) {
      try {
        [IO.Directory]::Move($backupPath, $ReleaseRoot)
      } catch {
        Write-Warning "Could not restore the previous package from ${backupPath}: $_"
      }
    }
    throw $publishError
  }
}

function Get-TextSha256([string]$Value) {
  $sha = [Security.Cryptography.SHA256]::Create()
  try {
    return [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Value))).Replace("-", "").ToLowerInvariant()
  } finally {
    $sha.Dispose()
  }
}

function Get-PortableFileSha256([string]$Path) {
  $sha = [Security.Cryptography.SHA256]::Create()
  $stream = [IO.File]::OpenRead($Path)
  try {
    return [BitConverter]::ToString($sha.ComputeHash($stream)).Replace("-", "").ToLowerInvariant()
  } finally {
    $stream.Dispose()
    $sha.Dispose()
  }
}

function Download-File([string]$Url, [string]$Target, [string]$Sha256 = "") {
  if ((Test-Path -LiteralPath $Target -PathType Leaf) -and
      (-not $Sha256 -or (Get-PortableFileSha256 $Target) -eq $Sha256)) {
    return
  }
  Write-Host "Downloading $Url"
  $partial = "$Target.$BuildId.partial"
  try {
    & curl.exe --fail --silent --show-error --location --retry 2 --connect-timeout 20 --max-time 600 -o $partial $Url
    if ($LASTEXITCODE -ne 0) { throw "Download failed ($LASTEXITCODE): $Url" }
    if ($Sha256 -and (Get-PortableFileSha256 $partial) -ne $Sha256) {
      throw "Download SHA-256 mismatch: $Url"
    }
    Move-Item -LiteralPath $partial -Destination $Target -Force
  } finally {
    if (Test-Path -LiteralPath $partial -PathType Leaf) { Remove-Item -LiteralPath $partial -Force }
  }
}

function Find-VisualStudioPath([string]$RelativePattern) {
  $vswhere = Join-Path ${env:ProgramFiles(x86)} "Microsoft Visual Studio\Installer\vswhere.exe"
  & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -find $RelativePattern |
    Where-Object { $_ -notmatch '\\onecore\\' } | Select-Object -First 1
}

function Install-PortableCppRuntime {
  $runtimeDll = Find-VisualStudioPath 'VC\Redist\MSVC\**\x64\Microsoft.VC*.CRT\msvcp140.dll'
  if (-not $runtimeDll) { throw "The Visual Studio x64 C++ redistributable files were not found." }
  $runtimeDir = Split-Path $runtimeDll
  $inventory = foreach ($name in @("msvcp140.dll", "msvcp140_1.dll", "vcruntime140.dll", "vcruntime140_1.dll")) {
    $file = Get-Item -LiteralPath (Join-Path $runtimeDir $name)
    Copy-Item -LiteralPath $file.FullName -Destination $PythonDir -Force
    "$name $($file.VersionInfo.FileVersion)"
  }
  Set-Content -LiteralPath (Join-Path $NoticesDir "visual-cpp-runtime.txt") -Encoding UTF8 -Value $inventory
}

function Install-PortableFfmpeg {
  $notice = Join-Path $NoticesDir "FFmpeg"
  $bin = Join-Path $FfmpegDir "bin"
  New-Item -ItemType Directory -Force -Path $notice,$bin | Out-Null
  if ($FfmpegUrl) {
    $cacheKey = Get-TextSha256 "$FfmpegUrl|${FfmpegSha256}"
    $ffmpegZip = Join-Path $CacheDir "ffmpeg-$cacheKey.zip"
    Download-File $FfmpegUrl $ffmpegZip $FfmpegSha256
    $unpack = Join-Path $PortableRoot ".ffmpeg-unpack"
    Assert-ProjectPath $unpack
    Expand-Archive -LiteralPath $ffmpegZip -DestinationPath $unpack
    $tools = @(Get-ChildItem -LiteralPath $unpack -Recurse -File -Filter "ffmpeg.exe")
    if ($tools.Count -ne 1) { throw "Expected one ffmpeg.exe in the supplied ZIP." }
    $upstream = $tools[0].Directory.FullName
    Copy-Item -LiteralPath $tools[0].FullName,(Join-Path $upstream "ffprobe.exe") -Destination $bin
    Get-ChildItem -LiteralPath $upstream -File -Filter "*.dll" | Copy-Item -Destination $bin
    $licenses = @(Get-ChildItem -LiteralPath $unpack -Recurse -File -Include "LICENSE*","COPYING*","NOTICE*")
    if (-not $licenses.Count) { throw "The supplied FFmpeg ZIP must include its license files." }
    foreach ($file in $licenses) {
      $relative = $file.FullName.Substring($unpack.Length + 1)
      $target = Join-Path (Join-Path $notice "upstream") $relative
      New-Item -ItemType Directory -Force -Path (Split-Path $target -Parent) | Out-Null
      Copy-Item -LiteralPath $file.FullName -Destination $target
    }
    Copy-Item -LiteralPath $FfmpegSourceArchive -Destination $notice
    $sourceHash = Get-PortableFileSha256 (Resolve-Path -LiteralPath $FfmpegSourceArchive).Path
    Set-Content -LiteralPath (Join-Path $notice "provenance.txt") -Encoding UTF8 -Value @(
      "Binary archive: $FfmpegUrl", "Binary SHA-256: $FfmpegSha256", "Corresponding source SHA-256: $sourceHash"
    )
    Remove-Item -LiteralPath $unpack -Recurse -Force
  } else {
    . (Join-Path $PSScriptRoot "build_ffmpeg_windows_lgpl.ps1")
    Build-PortableFfmpeg $bin $notice
  }

  foreach ($tool in @("ffmpeg.exe", "ffprobe.exe")) {
    $exe = Join-Path $bin $tool
    $versions = & $exe -version
    if ($LASTEXITCODE -ne 0 -or ($versions -join [Environment]::NewLine) -match '--enable-(gpl|nonfree)(\s|$)' -or
        -not (Get-ChildItem -LiteralPath $bin -File -Filter "avcodec*.dll")) {
      throw "Expected a redistributable shared LGPL build of $tool."
    }
    $license = & $exe -L
    if ($LASTEXITCODE -ne 0 -or ($license -join [Environment]::NewLine) -notmatch "Lesser General Public License") {
      throw "The self-reported license for $tool is not LGPL."
    }
    Set-Content -LiteralPath (Join-Path $notice "$tool-version.txt") -Value $versions -Encoding UTF8
  }
}

function Build-PortableDirectory {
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
  Install-PortableFfmpeg
  $PythonZip = Join-Path $CacheDir (Split-Path $PythonUrl -Leaf)
  Download-File $PythonUrl $PythonZip
  Expand-Archive -LiteralPath $PythonZip -DestinationPath $PythonDir -Force
  Install-PortableCppRuntime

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
  $EnginePackages = @("ctranslate2==4.7.1", "huggingface-hub==1.14.0", "tokenizers==0.23.3", "onnxruntime<2,>=1.14", "flatbuffers==25.12.19", "tqdm==4.70.1")
  if (-not $CudaDllZipUrl) {
    $EnginePackages += @("nvidia-cublas-cu12==12.9.2.10", "nvidia-cudnn-cu12==9.24.0.43", "nvidia-cuda-nvrtc-cu12==12.9.86")
  }
  $WheelCache = Join-Path $RepoRoot "downloads\cuda-wheels"
  $PipOptions = @()
  if (Test-Path -LiteralPath $WheelCache) { $PipOptions += @("--find-links", $WheelCache) }
  & (Join-Path $PythonDir "python.exe") -m pip install @PipOptions @EnginePackages
  if ($LASTEXITCODE -ne 0) { throw "Portable engine dependency installation failed ($LASTEXITCODE)." }

  $portablePython = Join-Path $PythonDir "python.exe"
  & $portablePython -m pip install --no-deps "faster-whisper==1.2.1"
  if ($LASTEXITCODE -ne 0) { throw "Portable faster-whisper installation failed ($LASTEXITCODE)." }
  & $portablePython (Join-Path $PSScriptRoot "prepare_portable_whisper.py")
  if ($LASTEXITCODE -ne 0) { throw "Portable WAV decoder preparation failed ($LASTEXITCODE)." }
  & $portablePython -m pip check
  if ($LASTEXITCODE -ne 0) { throw "Portable Python dependency validation failed ($LASTEXITCODE)." }
  & $portablePython -c "import faster_whisper; import importlib.util; assert importlib.util.find_spec('av') is None"
  if ($LASTEXITCODE -ne 0) { throw "Portable decoding dependency check failed ($LASTEXITCODE)." }

  $openMpDll = Join-Path $PythonDir "Lib\site-packages\ctranslate2\libiomp5md.dll"
  $openMpSha256 = "982233366b0afcda1e0f55a0b134097e35b779613f54ddb69e685e6cd06b755f"
  if ((Get-PortableFileSha256 $openMpDll) -ne $openMpSha256) {
    throw "The bundled OpenMP runtime no longer matches the version covered by the bundled Intel notices."
  }

  Copy-Item -LiteralPath (Join-Path $RepoRoot "LICENSE") -Destination $PortableRoot
  Copy-Item -LiteralPath (Join-Path $PSScriptRoot "prepare_portable_whisper.py") -Destination $NoticesDir
  Copy-Item -LiteralPath (Join-Path $PSScriptRoot "PORTABLE_THIRD_PARTY_NOTICES.txt") -Destination $NoticesDir
  Copy-Item -LiteralPath (Join-Path $PSScriptRoot "portable-notices") -Destination (Join-Path $NoticesDir "python") -Recurse
  & $portablePython -m pip list --format=freeze |
    Set-Content -LiteralPath (Join-Path $NoticesDir "python-packages.txt") -Encoding UTF8
  if ($LASTEXITCODE -ne 0) { throw "Portable dependency inventory failed ($LASTEXITCODE)." }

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

首次使用请进入“模型管理”。

1. 点击“下载并使用 faster-whisper small”（约 500 MB，CPU 可用），下载完成后会自动选中。也可以选择其他模型。
2. 需手动准备时，按模型卡片的文件列表下载，在“手动放入目录”点击“打开目录”，把必需文件直接放入打开的目录。默认在程序旁的 `models\` 下，每个模型使用单独的子目录。
3. 手动放入后点击“重新扫描”，确认文件齐全并点击“使用”。模型就绪后即可进入“转写任务”离线处理。

转写结果保存在 `output\` 下对应视频目录；复制或分享 `analysis\tutorial.md` 图文教程时，请一并保留同目录的 `analysis\images\` 截图文件夹。

模型文件不会随便携包内置，避免包体过大。
'@
Set-Content -LiteralPath (Join-Path $PortableRoot "README.txt") -Value $Readme -Encoding UTF8

if (-not $SkipRuntimeDownload) {
  Publish-PortableDirectory
}
Write-Host "Portable package created:"
Write-Host $ReleaseRoot
}

try {
  Build-PortableDirectory
} finally {
  if (-not $SkipRuntimeDownload -and (Test-Path -LiteralPath $PortableRoot -PathType Container)) {
    Assert-ProjectPath $PortableRoot
    try {
      Remove-Item -LiteralPath $PortableRoot -Recurse -Force
    } catch {
      Write-Warning "Could not remove the incomplete staging directory ${PortableRoot}: $_"
    }
  }
}
