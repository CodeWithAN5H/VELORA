# VELORA — Design Deliverables Package

**Product:** VELORA — *Voice, Reimagined.*  
**Platform:** Windows Desktop (Flutter production handoff)  
**Source Spec:** [ui_design.md](../ui_design.md)

Open any `.html` file directly in Microsoft Edge or Chrome — all prototypes run 100% offline with zero build step or server required.

---

## Quick Start

| Deliverable | Open |
|---|---|
| **Full Interactive Studio Prototype** (all 8 screens + launch intro + state switcher) | [prototypes/main_app/index.html](prototypes/main_app/index.html) |
| **Launch Intro & Boot Sequence Lab** (normal, slow init, failure recovery) | [prototypes/launch_intro/index.html](prototypes/launch_intro/index.html) |
| **Brand Identity & Logo Sheet** (concepts, clear-space, taskbar preview) | [brand/identity_references/brand-sheet.html](brand/identity_references/brand-sheet.html) |
| **Color System** (WCAG-audited obsidian palette, click-to-copy tokens) | [design_system/colors/color-system.html](design_system/colors/color-system.html) |
| **Typography System** (scale, font stacks, tabular numerals) | [design_system/typography/typography-system.html](design_system/typography/typography-system.html) |
| **Component Library** (all 23 reusable primitives & states) | [design_system/components/component-library.html](design_system/components/component-library.html) |
| **Motion & Animation System** (interactive easing & reduced-motion lab) | [design_system/motion/motion-system.html](design_system/motion/motion-system.html) |
| **Flutter Implementation Handoff** | [references/visual_references/flutter-handoff.md](references/visual_references/flutter-handoff.md) |

## Standalone Screen Previews

- [Generate](prototypes/generate/index.html)
- [Voice Lab](prototypes/voice_lab/index.html)
- [Expression Lab](prototypes/expression_lab/index.html)
- [Dialogue Studio](prototypes/dialogue_studio/index.html)
- [Dubbing Studio](prototypes/dubbing_studio/index.html)
- [Audio Workshop](prototypes/audio_workshop/index.html)
- [Developer Hub](prototypes/developer_hub/index.html)
- [Settings](prototypes/settings/index.html)

## Brand & Exported Assets

- **Vector Logos (`brand/logo/`):** primary, tagline, stacked, icon-only, monochrome light, monochrome dark, light-background color variant.
- **Desktop App Icon (`brand/app_icon/`):** squircle & square SVGs, multi-size Windows `velora.ico` (16–256 px), and transparent PNG exports (`16`–`1024 px`).
- **Assets (`assets/`):** transparent logo PNGs, 24 custom 24×24 SVG studio icons, photorealistic Dubbing Studio preview frame (`dubbing-video-frame.png`), and ambient launch backdrop (`velora-ambient-bg.png`).
- **Machine-readable Tokens:** [design_system/tokens.json](design_system/tokens.json) & [design_system/velora_theme.css](design_system/velora_theme.css).
- **Rendered Previews:** [previews/screenshots/](previews/screenshots/)
