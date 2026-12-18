# Contributing to SecureVault Mobile (锁匣)

Thank you for your interest in contributing to **SecureVault Mobile**! This guide covers everything you need to build, debug, and test the shared Rust core and all three native apps (**HarmonyOS NEXT**, **Android**, and **iOS**).

---

## 1. Prerequisites

- **Rust** (stable via [rustup](https://rustup.rs))
- **Platform SDKs** (install only the platforms you work on):
  - **HarmonyOS NEXT**: DevEco Studio (HarmonyOS SDK 5.0 / API 12+) + `rustup target add aarch64-unknown-linux-ohos`
  - **Android**: Android Studio (JDK 17, Android SDK 35, NDK 27+, CMake 3.22+) + `cargo install cargo-ndk --locked` + `rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android`
  - **iOS (macOS)**: Xcode 15+, [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`) + `rustup target add aarch64-apple-ios aarch64-apple-ios-sim`

---

## 2. Shared Rust Core (`core/rust`)

All cryptography (Argon2id, PBKDF2, AES-256-GCM), KDBX4 import/export, TOTP, and WebDAV sync live in `core/rust`.

```bash
cd core/rust
cargo check
cargo test
```

---

## 3. Building & Debugging Each Platform

### HarmonyOS NEXT (`apps/harmonyos`)

1. **Cross-compile `libsecurevault_core.so`** (required only when `core/rust` changes; see `.github/workflows/release.yml` for the exact OpenHarmony NDK environment variables):
   ```bash
   cd core/rust
   # Set CC/CXX/AR/SYSROOT/RUSTFLAGS pointing to your OpenHarmony NDK clang, then:
   cargo build --release --target aarch64-unknown-linux-ohos
   mkdir -p ../../apps/harmonyos/entry/libs/arm64-v8a
   cp target/aarch64-unknown-linux-ohos/release/libsecurevault_core.so ../../apps/harmonyos/entry/libs/arm64-v8a/
   ```
2. **Build & Run in DevEco Studio**:
   - Open `apps/harmonyos` in DevEco Studio.
   - Go to **File → Project Structure → Signing Configs** and enable **Automatically generate signature** (for device testing).
   - Connect a HarmonyOS NEXT device (API 12+) and click **Run (▶)**, or build via CLI:
     ```bash
     cd apps/harmonyos
     ohpm install --all
     hvigorw assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
     ```

### Android (`apps/android`)

1. **Build Rust `.so` libraries for Android ABIs**:
   ```bash
   cd core/rust
   RUSTFLAGS="-C link-arg=-Wl,-soname,libsecurevault_core.so" \
   cargo ndk \
     -t arm64-v8a \
     -t armeabi-v7a \
     -t x86_64 \
     -o ../../apps/android/app/src/main/jniLibs \
     build --release
   ```
2. **Build & Debug APK**:
   - Open `apps/android` in Android Studio and click **Run**, or build via Gradle:
     ```bash
     cd apps/android
     ./gradlew assembleDebug
     ```
   - Output APK: `apps/android/app/build/outputs/apk/debug/`

### iOS (`apps/ios`, macOS only)

1. **Build Rust static library (`libsecurevault_core.a`)**:
   ```bash
   # For physical devices (arm64); use aarch64-apple-ios-sim for Apple Silicon Simulator
   IPHONEOS_DEPLOYMENT_TARGET=15.0 cargo build --release --manifest-path core/rust/Cargo.toml --target aarch64-apple-ios
   mkdir -p apps/ios/Libs
   cp core/rust/target/aarch64-apple-ios/release/libsecurevault_core.a apps/ios/Libs/
   ```
2. **Generate Xcode Project & Run**:
   ```bash
   cd apps/ios
   xcodegen generate
   open Suoxia.xcodeproj
   ```
   Select your development team in Xcode Signing & Capabilities, then build and run on iOS 15.0+ device or Simulator.

---

## 4. Architecture & Security Guidelines

- **Zero plaintext key storage**: Never persist plaintext master passwords or WebDAV passwords on disk.
- **Keep heavy work off the UI thread**: Run KDF (Argon2id/PBKDF2), KDBX4, and WebDAV I/O asynchronously off the main thread.
- **Cross-Platform Parity**: Keep HarmonyOS (`apps/harmonyos`), Android (`apps/android`), and iOS (`apps/ios`) interactions, state transitions, and copy aligned while using each platform's native capabilities.
- **Desktop Compatibility**: Keep `vault.enc`, encrypted `.json`, `.kdbx`, and WebDAV payloads 100% compatible with [SecureVault Desktop](https://github.com/NovanJex/SecureVault).
- **Signing Hygiene**: Never commit personal keystores or local signing configurations (such as auto-generated `signingConfigs` in `apps/harmonyos/build-profile.json5`).
