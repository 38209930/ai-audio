#!/usr/bin/env bash
set -euo pipefail

# Run from the FFmpeg source directory with the x64 Visual C++ tools on PATH.
if [[ $# -eq 2 ]]; then
  cd "$(/usr/bin/cygpath -u "$1")"
  vc_bin="$(/usr/bin/cygpath -u "${VCToolsInstallDir:?Run vcvars64.bat first}")/bin/Hostx64/x64"
  export PATH="$vc_bin:$(/usr/bin/cygpath -u "$2"):$PATH:/usr/bin"
fi
if [[ "$(command -v link)" == /usr/bin/link* ]]; then
  echo "Place the Visual C++ tools ahead of the Unix tools on PATH." >&2
  exit 1
fi

# FFmpeg's compiler detection expects English banners, even on hosts whose
# Visual Studio installation has only a localized language pack.
mkdir -p .portable-tools
cat > .portable-tools/cc <<'EOF'
#!/usr/bin/env bash
if [[ $# -eq 0 || ( $# -eq 1 && $1 == -nologo- ) ]]; then
  printf 'Microsoft Visual C/C++ Compiler Version %s\n' "${VCToolsVersion:-unknown}"
  exit 0
fi
exec cl.exe "$@"
EOF
cat > .portable-tools/ld <<'EOF'
#!/usr/bin/env bash
if [[ $# -eq 0 || ( $# -eq 1 && $1 == -nologo- ) ]]; then
  printf 'Microsoft Incremental Linker Version %s\n' "${VCToolsVersion:-unknown}"
  exit 0
fi
exec link.exe "$@"
EOF
chmod +x .portable-tools/{cc,ld}

./configure \
  --toolchain=msvc --arch=x86_64 --target-os=win64 \
  --cc=./.portable-tools/cc --cxx=./.portable-tools/cc --ld=./.portable-tools/ld \
  --host-cc=./.portable-tools/cc --host-ld=./.portable-tools/ld \
  --disable-autodetect --disable-gpl --disable-nonfree \
  --disable-doc --disable-debug --disable-x86asm --disable-ffplay \
  --disable-network --disable-static --enable-shared

make -j "${FFMPEG_BUILD_JOBS:-8}"
