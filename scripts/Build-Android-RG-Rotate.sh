#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
NDK_REV="29.0.14206865"
BUILD_DIR="$ROOT/build/android-rg-rotate"
STAGE_DIR="$ROOT/build/android-rg-rotate-stage"
APK_DIR="$ROOT/build/android-packages"
JOBS="${CMAKE_BUILD_PARALLEL_LEVEL:-$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 4)}"
ROM_V77="${DKR_ROM_V77:-}"
PREPARE=1
RELEASE=0
SKIP_PREPARE_DEPS=0

usage() {
  cat <<EOF
Usage: $(basename "$0") --rom-v77 <US v1.0 ROM> [options]
  --rom-v77 PATH     US v1.0 ROM path (or set DKR_ROM_V77)
  --no-prepare       Skip scripts/Prepare-DKR-Runtime-macOS.sh when payloads exist
  --release          Build a release-signed APK when signing env vars are set
  --skip-deps        Pass --skip-deps to the prepare script on macOS
  --jobs N           Parallel compile jobs
  --build-dir DIR    CMake build directory (default: build/android-rg-rotate)
Prepares US v1.0 only, cross-compiles arm64-v8a for API 31, and writes an APK under build/android-packages/.
Requires ANDROID_HOME or ANDROID_SDK_ROOT, NDK ${NDK_REV}, JDK 17+, CMake, Ninja, and Python 3.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
  --rom-v77)
    ROM_V77="$2"
    shift
    ;;
  --no-prepare) PREPARE=0 ;;
  --release) RELEASE=1 ;;
  --skip-deps) SKIP_PREPARE_DEPS=1 ;;
  --jobs)
    JOBS="$2"
    shift
    ;;
  --build-dir)
    BUILD_DIR="$2"
    shift
    ;;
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

[[ -n "$ROM_V77" && -f "$ROM_V77" ]] || {
  usage >&2
  exit 1
}

SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
[[ -n "$SDK" && -d "$SDK" ]] || {
  echo "Set ANDROID_HOME or ANDROID_SDK_ROOT to the Android SDK." >&2
  exit 1
}
NDK="$SDK/ndk/$NDK_REV"
[[ -f "$NDK/source.properties" ]] || {
  echo "Install NDK ${NDK_REV} (sdkmanager \"ndk;${NDK_REV}\")." >&2
  exit 1
}

host="$(uname -s | tr '[:upper:]' '[:lower:]')"
case "$host" in
darwin*) TOOLCHAIN="darwin-x86_64" ;;
linux*) TOOLCHAIN="linux-x86_64" ;;
*)
  echo "This build script supports macOS and Linux hosts only." >&2
  exit 1
  ;;
esac

PREPARED="$ROOT/build/prepared"
GENERATED_V77="$ROOT/build/generated/v77/RecompiledFuncs"
need_prepare=0
[[ "$PREPARE" -eq 1 ]] && need_prepare=1
[[ -f "$PREPARED/prepared.json" && -d "$GENERATED_V77" ]] && need_prepare=0

if [[ "$need_prepare" -eq 1 ]]; then
  prepare_args=(--rom-v77 "$ROM_V77" --output "$ROOT/build/generated")
  [[ "$SKIP_PREPARE_DEPS" -eq 1 ]] && prepare_args+=(--skip-deps)
  if [[ "$host" != darwin* ]]; then
    echo "Generating the v77 CPU payload requires macOS (scripts/Prepare-DKR-Runtime-macOS.sh)." >&2
    echo "Run prepare on a Mac, copy build/prepared and build/generated, then re-run with --no-prepare." >&2
    exit 1
  fi
  "$SCRIPT_DIR/Prepare-DKR-Runtime-macOS.sh" "${prepare_args[@]}"
else
  bootstrap_only=()
  [[ -f "$ROOT/extern/n64-modern-runtime/CMakeLists.txt" ]] || bootstrap_only+=(n64-modern-runtime)
  [[ -f "$ROOT/extern/rt64/CMakeLists.txt" ]] || bootstrap_only+=(rt64)
  [[ -f "$ROOT/extern/sdl2/CMakeLists.txt" ]] || bootstrap_only+=(sdl2)
  if ((${#bootstrap_only[@]} > 0)); then
    bootstrap_args=()
    for name in "${bootstrap_only[@]}"; do
      bootstrap_args+=(--only "$name")
    done
    python3 "$ROOT/scripts/bootstrap_dependencies.py" "${bootstrap_args[@]}"
    python3 "$ROOT/scripts/apply_dependency_patches.py"
  fi
fi

SDL_SOURCE="$ROOT/extern/sdl2"
[[ -f "$SDL_SOURCE/CMakeLists.txt" ]] || {
  echo "SDL2 source is missing under extern/sdl2." >&2
  exit 1
}

HOST_TOOLS="$ROOT/build/android-host-tools"
mkdir -p "$HOST_TOOLS"
if [[ ! -x "$HOST_TOOLS/file_to_c" ]]; then
  c++ -std=c++17 -O2 -o "$HOST_TOOLS/file_to_c" "$ROOT/extern/rt64/src/tools/file_to_c/file_to_c.cpp"
fi

rm -rf "$STAGE_DIR"
mkdir -p "$APK_DIR"

cmake -S "$ROOT/runtime-recomp" -B "$BUILD_DIR" -G Ninja \
  -DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" \
  -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-31 -DANDROID_STL=c++_shared \
  -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=OFF \
  -DDKR_RUNTIME_BUILD_GENERATED=ON -DDKR_RUNTIME_BUILD_RT64=ON \
  -DDKR_RUNTIME_BUILD_US_V80=OFF \
  -DDKR_ANDROID_SDL2_SOURCE="$SDL_SOURCE" \
  -DDKR_HOST_FILE_TO_C="$HOST_TOOLS/file_to_c" \
  -DDKR_PREPARED_DIR="$PREPARED"

cmake --build "$BUILD_DIR" --target DKRPortGame --parallel "$JOBS"

GRADLE="$ROOT/packaging/android/gradlew"
if [[ ! -x "$GRADLE" ]]; then
  if GRADLE_SYS="$(command -v gradle 2>/dev/null)"; then
    GRADLE="$GRADLE_SYS"
  else
    echo "Neither packaging/android/gradlew nor gradle on PATH." >&2
    exit 1
  fi
else
  chmod +x "$GRADLE"
fi
package_args=(
  --build-dir "$BUILD_DIR"
  --sdl-source "$SDL_SOURCE"
  --ndk "$NDK"
  --stage-dir "$STAGE_DIR"
  --gradle "$GRADLE"
  --output-dir "$APK_DIR"
)
[[ "$RELEASE" -eq 1 ]] && package_args+=(--release)
"$SCRIPT_DIR/Package-Android-Preview.sh" "${package_args[@]}"

echo "[OK] Android RG Rotate APK ready in $APK_DIR"