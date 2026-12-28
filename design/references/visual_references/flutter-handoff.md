# VELORA — Flutter Production Handoff Blueprint

This guide translates the approved **VELORA** design system and interactive HTML prototypes into a Windows-first **Flutter** desktop implementation without guesswork.

> **Source of truth:** [tokens.json](../../design_system/tokens.json) · [velora_theme.css](../../design_system/velora_theme.css) · [Main Prototype](../../prototypes/main_app/index.html)

---

## 1. Visual Theme (`ThemeData` / `ColorScheme`)

```dart
abstract final class VeloraColors {
  static const canvas = Color(0xFF090A0E);
  static const sidebar = Color(0xFF0D0F15);
  static const recessed = Color(0xFF0B0D12);
  static const panel = Color(0xFF12151D);
  static const elevated = Color(0xFF171B25);
  static const hover = Color(0xFF1E2330);
  static const active = Color(0xFF252B3B);

  static const borderSubtle = Color(0x11FFFFFF);   // ~6.5%
  static const borderDefault = Color(0x1CFFFFFF);  // ~11%
  static const borderAccessible = Color(0xFF5A647A); // 3.08:1 on panel

  static const accent = Color(0xFF7B6CF6);         // marks, focus ring, waveform
  static const accentSolid = Color(0xFF6455E3);    // primary button (5.32:1 white)
  static const accentHover = Color(0xFF5D4EDB);    // hover (5.87:1 white)
  static const accentText = Color(0xFFA599FF);     // dark-bg accent label
  static const cyan = Color(0xFF38BDF8);           // playhead, live indicators

  static const textPrimary = Color(0xFFF1F3F9);    // 16.45:1 on panel
  static const textSecondary = Color(0xFFA6B0C3);  // 8.36:1 on panel
  static const textMuted = Color(0xFF8792A8);      // 5.50:1 on elevated

  static const success = Color(0xFF34D399);
  static const warning = Color(0xFFF5B041);
  static const error = Color(0xFFF26D78);
  static const info = Color(0xFF60A5FA);

  static const brandGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF7B6CF6), Color(0xFF5B8DEF), Color(0xFF38BDF8)],
  );
}
```

- **WCAG Discipline:** Never place white text directly on `#7B6CF6` (`3.95:1`). Always use `accentSolid` (`#6455E3`, `5.32:1`) for filled primary buttons and `accentText` (`#A599FF`) for accent links/labels on dark surfaces.
- **Non-color state cues:** Pair every semantic status badge with both an icon/glyph and text label.

## 2. Typography

- Primary font: `Inter` (bundled variable/weights 400, 500, 600, 700) with `Segoe UI` fallback on Windows.
- Technical monospace: `JetBrains Mono` / `Cascadia Code`.
- Always apply `fontFeatures: [FontFeature.tabularFigures()]` on timecodes, VRAM readouts, sliders, durations, and API log tables.

## 3. Desktop Shell & Window Adaptability

| Breakpoint | Behavior |
|---|---|
| `≥ 1180 px` | Full 228 px sidebar + main workspace + 310 px inspector + full header telemetry pills |
| `980–1179 px` | Compact 268 px inspector; secondary telemetry pill hides gracefully |
| `< 980 px` (min `960×640`) | Single-column scroll or drawer inspector; sidebar defaults collapsible (`64 px` rail) |

- **Windows Icon:** Embed `design/brand/app_icon/velora.ico` in `windows/runner/resources/app_icon.ico`.
- **State Preservation:** Use `IndexedStack` (or `StatefulShellRoute.indexedStack` in `go_router`) so switching between Generate, Voice Lab, Dialogue Studio, and Dubbing Studio never loses typed text, scroll positions, or timeline state.

## 4. Launch Intro Choreography (~2.1 s, unskippable)

1. Run background initialization concurrently (`config`, `SQLite`, `API bridge`, `model manager` metadata, `storage paths`, `voice library index`).
2. Render `velora-ambient-bg.png` at ~48% opacity over `#07080C`.
3. Animate `velora-logo-icon.svg` (680 ms decelerate fade + scale `0.90 → 1.0`).
4. Reveal `VELORA` wordmark (+420 ms) and `VOICE, REIMAGINED.` (+760 ms).
5. Show honest initialization state: if services exceed 2.1 s, transition cleanly to an indeterminate progress bar with real step text (never freeze at a fake 99%).
6. On failure, display the actionable recovery screen (`Retry Startup`, `Open Safe Mode`, real failed step marker).

## 5. Motion Tokens

- Micro-interactions: `140 ms` · `Cubic(0.2, 0.0, 0.0, 1.0)`
- Controls (toggles, tabs, popovers): `180 ms` · `Cubic(0.16, 1.0, 0.3, 1.0)`
- Screen transitions: `240 ms` · `FadeTransition` + `SlideTransition(Offset(0, 0.015) → Offset.zero)`
- Drawer / sidebar rail collapse: `260–280 ms` · `Cubic(0.16, 1.0, 0.3, 1.0)`
- Respect `MediaQuery.disableAnimationsOf(context)` AND expose the Settings → Appearance **Reduced Motion** toggle.

## 6. Custom Audio Visualizers

- Build waveforms and timeline meters with `CustomPainter` + `RepaintBoundary` driven strictly by real audio PCM buffers / playback position (never fake continuous wave animation when idle).
- Active played bars use `#7B6CF6` transitioning to `#38BDF8` near the playhead; unplayed bars use `Color(0x40A6B0C3)`.
