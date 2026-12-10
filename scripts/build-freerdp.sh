#!/bin/bash
# Builds the FreeRDP libraries HostDeck needs into ./vendor/freerdp (no clients, server, X11, SDL or ffmpeg).
# Usage: scripts/build-freerdp.sh /path/to/FreeRDP-source
set -euo pipefail
cd "$(dirname "$0")/.."
SRC="${1:?path to the unpacked FreeRDP source}"
PREFIX="$PWD/vendor/freerdp"
BUILD="$PWD/vendor/build-freerdp"
BREW="$(brew --prefix)"
cmake -S "$SRC" -B "$BUILD" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$PREFIX" \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=13.0 \
  -DCMAKE_INSTALL_NAME_DIR="@rpath" -DCMAKE_MACOSX_RPATH=ON \
  -DOPENSSL_ROOT_DIR="$BREW/opt/openssl@4" \
  -DCMAKE_PREFIX_PATH="$BREW/opt/openssl@4;$BREW/opt/jansson;$BREW/opt/jpeg-turbo" \
  -DWITH_CLIENT=OFF -DWITH_CLIENT_SDL=OFF -DWITH_SERVER=OFF -DWITH_SAMPLE=OFF -DWITH_X11=OFF \
  -DWITH_SHADOW=OFF -DWITH_PROXY=OFF -DWITH_PLATFORM_SERVER=OFF -DWITH_MANPAGES=OFF \
  -DWITH_FFMPEG=OFF -DWITH_SWSCALE=OFF -DWITH_DSP_FFMPEG=OFF -DWITH_VIDEO_FFMPEG=OFF \
  -DWITH_CUPS=OFF -DWITH_PULSE=OFF -DWITH_ALSA=OFF -DWITH_OSS=OFF -DWITH_PCSC=OFF -DWITH_SMARTCARD_EMULATE=OFF \
  -DWITH_KRB5=OFF -DWITH_FUSE=OFF -DWITH_FIDO2=OFF -DCHANNEL_URBDRC=OFF -DWITH_CCACHE=OFF \
  -DWITH_SIMD=ON -DWITH_JPEG=OFF -DWITH_AAD=OFF -DWITH_WINPR_TOOLS=OFF -DWITH_BINARY_VERSIONING=OFF
cmake --build "$BUILD"
cmake --install "$BUILD"
echo "Installed FreeRDP into $PREFIX"
