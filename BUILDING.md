# Building SilverTape from Source

> Building and running SilverTape from source for **personal, non-commercial use** is permitted under the [PolyForm Noncommercial License 1.0.0](LICENSE). Distributing or selling the app or any derivative is not permitted.

## Prerequisites

- **Flutter SDK** (current stable channel) & Dart SDK
- **iOS / iPadOS / macOS:** Xcode (with iOS / macOS platform SDKs) and CocoaPods (`brew install cocoapods`)
- **Android / ChromeOS:** Android Studio / Android SDK, NDK, and CMake
- **Windows:** Visual Studio with Desktop C++ workload
- **Linux:** `clang`, `cmake`, `ninja-build`, `pkg-config`, `libgtk-3-dev`

## Setup

1. Initialize submodules (once `native/llama_cpp` is added in Phase 5):
   ```sh
   git submodule update --init --recursive
   ```
2. Fetch Dart/Flutter dependencies:
   ```sh
   flutter pub get
   ```
3. Run tests:
   ```sh
   dart test packages/fediverse_kit
   dart test packages/content_kit
   dart test packages/summarization_kit
   flutter test
   ```
4. Run on a physical device (recommended over mobile emulators/simulators for `llama.cpp`):
   - Set your own bundle identifier / `applicationId` and signing team for iOS/Android device builds.
   - `flutter run -d <device-id>`
5. On first use of the fallback summarization engine, approve the one-time Qwen GGUF model download.
