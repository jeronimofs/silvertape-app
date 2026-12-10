# Architectural Decisions (ADRs)

Record every non-obvious technical, licensing, or platform decision here.

---

## ADR-001: Cross-platform unification in Flutter
- **Date:** 2026-12-10
- **Decision:** Unify the former Android (Kotlin/Compose) and iOS (Swift/SwiftUI) specifications into a single **Flutter / Dart** codebase targeting iOS, iPadOS, macOS, Android, ChromeOS, Windows, and Linux.
- **Reason:** Eliminates cross-repo parity drift while sharing all protocol (`fediverse_kit`), content/opt-out (`content_kit`), and summarization pipeline (`summarization_kit`) logic.

## ADR-002: Unified UI design system (`SilverTapeTheme`)
- **Date:** 2026-12-10
- **Decision:** Use a single unified UI across all operating systems ("Editorial Calmo & Prata Fosca" — light `#F6F6F3`/`#FFFFFF` and dark `#0E1014`/`#161920` with slate-blue accent `#2F5D8A`/`#73A7DE`) rather than stock Cupertino vs. Material platform divergence.
- **Reason:** Consistent user experience and visual identity across mobile, tablet, and desktop.

## ADR-003: Per-platform GPU/CPU strategy for `llama.cpp`
- **Date:** 2026-12-10
- **Decision:** Use `llama.cpp` (MIT) with 4-bit GGUF Qwen models as the universal fallback engine, with Metal on Apple Silicon/iOS, Vulkan on Windows/Linux (with CPU fallback), and Arm64 CPU (`NEON`/`dotprod`/`i8mm`) + optional Vulkan with automatic CPU fallback on Android/ChromeOS.
- **Reason:** One permissive runtime and one model format across 7 OSes, while safely handling Android GPU driver variability.
