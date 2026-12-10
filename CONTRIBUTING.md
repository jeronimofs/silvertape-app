# Contributing to SilverTape

Thank you for your interest in contributing to SilverTape!

## Commercial distribution & Contributor License Agreement (CLA)

SilverTape's source code is licensed under the **PolyForm Noncommercial License 1.0.0** (see [LICENSE](LICENSE)). However, the copyright holder (Jerônimo Fagundes da Silva) distributes and sells the official binaries on the App Store, Google Play, and other platforms.

Because of this, **every pull request MUST include the following statement** in its description (or in a signed commit/comment):

> I certify that I have the right to submit this contribution, and I grant Jerônimo Fagundes da Silva a perpetual, worldwide, non-exclusive, royalty-free, irrevocable license to use, modify, distribute, and sublicense my contribution commercially (including on the App Store, Google Play, and desktop stores) under any license, including proprietary terms.

Pull requests without this grant cannot be merged.

## Rules for contributors

1. **Permissive dependencies only (§3.2):** No GPL, LGPL, AGPL, MPL, or non-commercial dependencies.
2. **Unified UI (§8):** Use the shared `SilverTapeTheme` and unified Flutter widgets across all platforms; do not introduce platform-divergent Cupertino/Material UI branches.
3. **Zero warnings & passing tests:** All code must pass `dart test`, `flutter test`, and `flutter analyze` with zero errors/warnings.
4. **License header:** Every source file must start with the standard PolyForm Noncommercial header (`https://github.com/jeronimofs/silvertape-app`).
