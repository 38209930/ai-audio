# Internal helper for build_windows_portable.ps1.
function Build-PortableFfmpeg([string]$Bin, [string]$Notice) {
  $version = "8.1.4"
  $root = Join-Path $CacheDir "ffmpeg-lgpl-build"
  Assert-ProjectPath $root
  New-Item -ItemType Directory -Force -Path $root | Out-Null
  $sourceName = "ffmpeg-$version.tar.xz"
  $source = Join-Path $root $sourceName
  $signature = "$source.asc"
  $key = Join-Path $root "ffmpeg-devel.asc"
  $signer = "FCF986EA15E6E293A5644F10B4322F04D67658D8"
  $sourceHash = "8155bdaf6640bfcec206d543a152832d1737a225eb64edf7d9e4f912f0f04bac"
  $url = "https://ffmpeg.org/releases/$sourceName"
  Download-File $url $source $sourceHash
  Download-File "$url.asc" $signature
  Download-File "https://ffmpeg.org/ffmpeg-devel.asc" $key

  $git = (Get-Command git.exe -ErrorAction Stop).Source
  $gitRoot = Split-Path (Split-Path $git)
  $bash = Join-Path $gitRoot "bin\bash.exe"
  $gpg = Join-Path $gitRoot "usr\bin\gpg.exe"
  $gpgv = Join-Path $gitRoot "usr\bin\gpgv.exe"
  $cygpath = Join-Path $gitRoot "usr\bin\cygpath.exe"
  if (-not (Test-Path -LiteralPath $bash) -or -not (Test-Path -LiteralPath $gpg) -or -not (Test-Path -LiteralPath $gpgv)) {
    throw "Git for Windows with Bash and GnuPG is required to build the default FFmpeg."
  }
  $keyring = Join-Path $root "release-keyring-$BuildId"
  Assert-ProjectPath $keyring
  New-Item -ItemType Directory -Path $keyring | Out-Null
  try {
    $gpgKeyring = & $cygpath -u (Join-Path $keyring "upstream.gpg")
    $gpgKey = & $cygpath -u $key
    $gpgSignature = & $cygpath -u $signature
    $gpgSource = & $cygpath -u $source
    & $gpg --no-options --batch --dearmor --output $gpgKeyring $gpgKey
    if ($LASTEXITCODE -ne 0) { throw "Could not load the FFmpeg signing key." }
    $verified = & $gpgv --keyring $gpgKeyring --status-fd 1 $gpgSignature $gpgSource
    if ($LASTEXITCODE -ne 0 -or -not ($verified -match "^\[GNUPG:\] VALIDSIG $signer\s")) {
      throw "FFmpeg upstream source signature verification failed."
    }
  } finally {
    Remove-Item -LiteralPath $keyring -Recurse -Force -ErrorAction SilentlyContinue
  }

  $recipe = Join-Path $PSScriptRoot "build_ffmpeg_windows_lgpl.sh"
  $recipeHash = Get-PortableFileSha256 $recipe
  $buildKey = Get-TextSha256 "$sourceHash|$recipeHash"
  $compiled = Join-Path $root "compiled-$buildKey"
  Assert-ProjectPath $compiled
  if (-not (Test-Path -LiteralPath (Join-Path $compiled "ffmpeg.exe") -PathType Leaf)) {
    $makeZip = Join-Path $root "make-4.4.1-3-x86_64.pkg.tar.zst"
    $makeHash = "af0bdba17f06fe037f0194069adaa31a8fe45f1a11381501896aea1fae37bd5d"
    Download-File "https://repo.msys2.org/msys/x86_64/make-4.4.1-3-x86_64.pkg.tar.zst" $makeZip $makeHash
    $build = Join-Path $root "compile-$BuildId"
    Assert-ProjectPath $build
    New-Item -ItemType Directory -Path $build | Out-Null
    try {
      & tar.exe -xf $source -C $build
      if ($LASTEXITCODE -ne 0) { throw "Could not extract the FFmpeg source." }
      & tar.exe -xf $makeZip -C $build usr/bin/make.exe
      if ($LASTEXITCODE -ne 0) { throw "Could not extract GNU Make." }
      $sourceDir = Join-Path $build "ffmpeg-$version"
      $vcvars = Find-VisualStudioPath 'VC\Auxiliary\Build\vcvars64.bat'
      if (-not $vcvars) { throw "Visual Studio x64 C++ Build Tools were not found." }

      $wrapper = Join-Path $build "compile.cmd"
      $shellRecipe = & $cygpath -u $recipe
      Set-Content -LiteralPath $wrapper -Encoding ASCII -Value @(
        '@echo off',
        ('call "{0}" || exit /b 1' -f $vcvars),
        ('"{0}" "{1}" "{2}" "{3}"' -f $bash, $shellRecipe, $sourceDir, (Join-Path $build "usr\bin")),
        'exit /b %errorlevel%'
      )
      & $wrapper
      if ($LASTEXITCODE -ne 0) {
        $status = $LASTEXITCODE
        $configLog = Join-Path $sourceDir "ffbuild\config.log"
        if (Test-Path -LiteralPath $configLog) {
          Get-Content -LiteralPath $configLog -Tail 40 | Write-Host
        }
        throw "FFmpeg source build failed ($status)."
      }
      $built = Join-Path $build "runtime"
      New-Item -ItemType Directory -Path $built | Out-Null
      Copy-Item -LiteralPath (Join-Path $sourceDir "ffmpeg.exe"),(Join-Path $sourceDir "ffprobe.exe"),(Join-Path $sourceDir "COPYING.LGPLv2.1") -Destination $built
      Get-ChildItem -LiteralPath $sourceDir -Directory -Filter "lib*" | ForEach-Object {
        Get-ChildItem -LiteralPath $_.FullName -File -Filter "*.dll" | Copy-Item -Destination $built
      }
      if (-not (Get-ChildItem -LiteralPath $built -File -Filter "avcodec*.dll")) {
        throw "FFmpeg source build did not produce shared libraries."
      }
      [IO.Directory]::Move($built, $compiled)
    } finally {
      Remove-Item -LiteralPath $build -Recurse -Force -ErrorAction SilentlyContinue
    }
  }
  Get-ChildItem -LiteralPath $compiled -File | Where-Object { $_.Extension -eq ".exe" -or $_.Name -match '-\d+\.dll$' } | Copy-Item -Destination $Bin
  Copy-Item -LiteralPath $source,$signature,$key,$recipe,(Join-Path $compiled "COPYING.LGPLv2.1") -Destination $Notice
  Set-Content -LiteralPath (Join-Path $Notice "provenance.txt") -Encoding UTF8 -Value @(
    "Upstream source: $url", "Source SHA-256: $sourceHash", "FFmpeg release signing key: $signer",
    "Build recipe SHA-256: $recipeHash", "Shared build from unmodified upstream source."
  )
}
