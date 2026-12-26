# DKR-R on Anbernic RG Rotate (Android)

Community handheld port targeting the RG Rotate (Tiger T618, Mali-G52 MP2, 720×720 display, Android 12 / API 31). Upstream Android builds remain experimental; this path focuses on a single-US-v1.0 (`v77`) retail ROM and ARM64 Vulkan defaults suited to Mali.

## What is in this branch

- `scripts/Build-Android-RG-Rotate.sh` — one-command prepare (v77 only), native compile, and APK packaging on macOS or Linux
- Optional US Rev A (`v80`) payload when you pass `--rom-v80` to `scripts/Prepare-DKR-Runtime-macOS.sh` and omit `-DDKR_RUNTIME_BUILD_US_V80=OFF`
- `retrogame_joypad` SDL routing in `DkrActivity` (combined joystick/gamepad source flags)
- Android auto-discovery of `/sdcard/N64/*.z64` (and the app private files directory) alongside the SAF picker
- Square-display-friendly defaults (4:3 render height on first launch) and existing Android prerotation/Vulkan pipeline cache paths
- Optional big-core affinity via `DKR_ANDROID_BIG_CORE_AFFINITY` (enabled by default; set to `0` to disable)

## macOS build (Konrad)

Prerequisites: Homebrew, JDK 17, Android SDK with NDK `29.0.14206865`, CMake, Ninja, Python 3. Only your local US v1.0 ROM — never commit it.

```bash
cd /path/to/DKR-R
export ANDROID_HOME="$HOME/Library/Android/sdk"
export DKR_ROM_V77="$HOME/path/to/Diddy Kong Racing (USA).z64"
chmod +x scripts/Build-Android-RG-Rotate.sh scripts/Package-Android-Preview.sh
scripts/Build-Android-RG-Rotate.sh --rom-v77 "$DKR_ROM_V77"
```

The APK appears under `build/android-packages/`. Install with `adb install -r build/android-packages/DKR-R-*-Android-arm64-preview.apk`.

Push a ROM without the picker:

```bash
adb shell mkdir -p /sdcard/N64
adb push "$DKR_ROM_V77" /sdcard/N64/dkr.z64
```

## Verify without a ROM

```bash
python3 scripts/bootstrap_dependencies.py --only n64-modern-runtime --only rt64 --only sdl2
python3 scripts/apply_dependency_patches.py
cmake -S runtime-recomp/tests/android_compile -B build/android-compile -G Ninja \
  -DCMAKE_TOOLCHAIN_FILE="$ANDROID_HOME/ndk/29.0.14206865/build/cmake/android.toolchain.cmake" \
  -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-28 -DANDROID_STL=c++_shared \
  -DCMAKE_BUILD_TYPE=Release
cmake --build build/android-compile --target DKRAndroidCompileCheck --parallel 4
python3 scripts/check.py
python3 scripts/verify_android_compile.py build/android-compile \
  --readelf "$ANDROID_HOME/ndk/29.0.14206865/toolchains/llvm/prebuilt/darwin-x86_64/bin/llvm-readelf"
```

Use `linux-x86_64` in the `llvm-readelf` path on Linux hosts.

## Performance notes (Tiger T618 / Mali-G52)

Release builds use `-O3` and `armv8-a+simd` on `arm64-v8a`. Vulkan startup already avoids unsupported features where Android patches qualify descriptor layouts and image formats; Mali-G52 on this device reports no `depthClamp`, `shaderClipDistance`, or `dualSrcBlend` — stay on MSAA off (default) and internal resolution `Original2x` or lower if framerate is tight. Persistent pipeline caches are written under the app private `pipeline-cache` directory. Profile on hardware with the in-app performance recorder before tuning further.