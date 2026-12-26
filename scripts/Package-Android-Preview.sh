#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<EOF
Usage: $(basename "$0") --build-dir DIR --sdl-source DIR --ndk DIR --stage-dir DIR --gradle GRADLE --output-dir DIR
  [--version NAME] [--version-code N] [--release]
Packages a debug (default) or release APK from an existing Android native build.
EOF
}

BUILD_DIR=""
SDL_SOURCE=""
NDK=""
STAGE=""
GRADLE=""
OUTPUT_DIR=""
VERSION=""
VERSION_CODE=0
RELEASE=0

while [[ $# -gt 0 ]]; do
  case "$1" in
  --build-dir) BUILD_DIR="$2"; shift ;;
  --sdl-source) SDL_SOURCE="$2"; shift ;;
  --ndk) NDK="$2"; shift ;;
  --stage-dir) STAGE="$2"; shift ;;
  --gradle) GRADLE="$2"; shift ;;
  --output-dir) OUTPUT_DIR="$2"; shift ;;
  --version) VERSION="$2"; shift ;;
  --version-code) VERSION_CODE="$2"; shift ;;
  --release) RELEASE=1 ;;
  -h | --help)
    usage
    exit 0
    ;;
  *)
    echo "Unknown option: $1" >&2
    usage >&2
    exit 1
    ;;
  esac
  shift
done

for var in BUILD_DIR SDL_SOURCE NDK STAGE GRADLE OUTPUT_DIR; do
  if [[ -z "${!var}" ]]; then
    usage >&2
    exit 1
  fi
done

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[[ -z "$VERSION" ]] && VERSION="$(tr -d ' \n\r\t' <"$ROOT/VERSION")"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.+-]+)?$ ]] || {
  echo "Invalid APK version: $VERSION" >&2
  exit 1
}
grep -q "DKR_RELEASE_VERSION:STRING=$VERSION" "$BUILD_DIR/CMakeCache.txt" || {
  echo "Native build version does not match requested APK version." >&2
  exit 1
}
for flag in DKR_ANDROID_RENDER_QUALIFICATION DKR_WATER_QUALIFICATION DKR_TASK_QUALIFICATION; do
  grep -qE "^${flag}:BOOL=(ON|1|TRUE|YES)$" "$BUILD_DIR/CMakeCache.txt" && {
    echo "Refusing to package a private qualification build (${flag})." >&2
    exit 1
  }
done
[[ -e "$STAGE" ]] && {
  echo "Choose a fresh staging directory." >&2
  exit 1
}

host="$(uname -s | tr '[:upper:]' '[:lower:]')"
case "$host" in
darwin*) TOOLCHAIN="darwin-x86_64" ;;
linux*) TOOLCHAIN="linux-x86_64" ;;
*)
  echo "Unsupported host for Android packaging: $host" >&2
  exit 1
  ;;
esac
STRIP="$NDK/toolchains/llvm/prebuilt/$TOOLCHAIN/bin/llvm-strip"
READELF="$NDK/toolchains/llvm/prebuilt/$TOOLCHAIN/bin/llvm-readelf"

NATIVE="$STAGE/jniLibs/arm64-v8a"
ASSETS="$STAGE/assets"
mkdir -p "$NATIVE" "$ASSETS" "$OUTPUT_DIR"

code_args=(--output "$ASSETS/Custom-Magic-Codes")
python3 "$ROOT/scripts/stage_magic_code_sdk.py" "${code_args[@]}"

LIBS=(
  "$BUILD_DIR/libDKR-R.so"
  "$BUILD_DIR/sdl2/libSDL2.so"
  "$BUILD_DIR/bin/Release/libexec/dkr-r/libDKR-R-ModWorker.so"
  "$NDK/toolchains/llvm/prebuilt/$TOOLCHAIN/sysroot/usr/lib/aarch64-linux-android/libc++_shared.so"
)
for lib in "${LIBS[@]}"; do
  [[ -f "$lib" ]] || {
    echo "Missing native library: $lib" >&2
    exit 1
  }
  "$READELF" -h "$lib" | grep -q AArch64 || {
    echo "Wrong native architecture: $lib" >&2
    exit 1
  }
  cp "$lib" "$NATIVE/"
  "$STRIP" --strip-debug "$NATIVE/$(basename "$lib")"
done

cp -R "$BUILD_DIR/assets" "$ASSETS/runtime"
NOTICES="$ASSETS/notices"
mkdir -p "$NOTICES"
for file in LICENSE.md THIRD_PARTY.md runtime-recomp/COPYING-NOTICE.md; do
  cp "$ROOT/$file" "$NOTICES/"
done
cp "$ROOT/docs/UPDATES.md" "$NOTICES/"
cp "$SDL_SOURCE/LICENSE.txt" "$NOTICES/SDL2-LICENSE.txt"
cp -R "$ROOT/packaging/licenses" "$NOTICES/licenses"

while IFS= read -r -d '' file; do
  case "${file##*.}" in
  z64 | v64 | n64 | eep | mpk | sra | fla | o2r | otr)
    echo "Game data in stage: $file" >&2
    exit 1
    ;;
  esac
  header="$(dd if="$file" bs=4 count=1 2>/dev/null | xxd -p)"
  case "$header" in
  80371240 | 37804012 | 40123780)
    echo "ROM header found in staging: $file" >&2
    exit 1
    ;;
  esac
done < <(find "$STAGE" -type f -print0)

VARIANT=debug
TASK=":app:assembleDebug"
SUFFIX="-preview"
if [[ "$RELEASE" -eq 1 ]]; then
  VARIANT=release
  TASK=":app:assembleRelease"
  SUFFIX=""
fi
VERSION_ARGS=(-PdkrVersionName="$VERSION")
[[ "$VERSION_CODE" -gt 0 ]] && VERSION_ARGS+=(-PdkrVersionCode="$VERSION_CODE")
"$GRADLE" -p "$ROOT/packaging/android" -PdkrSdlSource="$SDL_SOURCE" -PdkrNativeStage="$STAGE" "${VERSION_ARGS[@]}" :app:clean "$TASK" --no-daemon

OUTPUT="$OUTPUT_DIR/DKR-R-$VERSION-Android-arm64${SUFFIX}.apk"
[[ -e "$OUTPUT" ]] && {
  echo "Refusing to replace an existing APK: $OUTPUT" >&2
  exit 1
}
cp "$ROOT/packaging/android/app/build/outputs/apk/$VARIANT/app-$VARIANT.apk" "$OUTPUT"
if command -v sha256sum >/dev/null; then
  sha256sum "$OUTPUT"
else
  shasum -a 256 "$OUTPUT"
fi