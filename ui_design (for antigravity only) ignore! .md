# VELORA — UI Design Specification

**Product name:** VELORA  
**Tagline:** Voice, Reimagined.  
**Document:** `ui_design.md`  
**Platform:** Windows Desktop (primary)  
**UI Framework:** Flutter (production implementation happens separately)  
**Design & Prototyping Tool:** Antigravity  
**Status:** Approved Design Direction

---

# 1. Design Vision

VELORA is a local-first AI voice and audio creative studio for:

- AI speech generation.
- Voice cloning.
- Expressive speech generation.
- Character dialogue creation.
- AI video dubbing.
- Audio processing.
- Developer and agent integrations.

VELORA should feel like a premium, modern, professional creative application.

Its design must be:

- Visually attractive and recognizable.
- Dark, modern and sophisticated.
- Smooth, fluid and responsive.
- Dynamic without becoming visually overwhelming.
- Minimal without feeling empty or generic.
- Professional enough to feel like a finished commercial desktop application.

The application should feel like a carefully designed creative studio, not a generic AI dashboard or administration panel.

**Core principle: Every interaction should feel intentional, every screen should feel connected, and nothing should feel visually out of place.**

# 2. Visual Identity

## 2.1 Overall aesthetic

Use a combination of:

- Premium dark interface.
- Deep charcoal and near-black surfaces.
- Restrained gradients and accent lighting.
- Subtle glass-inspired surfaces where appropriate.
- Soft borders and carefully controlled shadows.
- Rounded but not excessively rounded components.
- Clean typography and strong visual hierarchy.
- Subtle depth and layered interface elements.

Avoid:
- Generic dashboard templates.
- Excessive neon colors.
- Overuse of glassmorphism.
- Excessive gradients.
- Oversized cards everywhere.
- Excessive empty space.
- Excessive borders and dividers.
- Cartoonish illustrations.
- Unnecessary decorative elements.

The interface should remain readable and practical even when displaying large amounts of information.

## 2.2 Color system

Establish a cohesive dark palette.

Suggested starting direction:

| Purpose | Color direction |
|---|---|
| Main background | Deep charcoal / near-black |
| Secondary background | Slightly lighter charcoal |
| Elevated surfaces | Dark graphite |
| Primary accent | Electric indigo / violet |
| Secondary accent | Subtle cool cyan |
| Primary text | Soft white |
| Secondary text | Muted cool grey |
| Borders | Low-contrast graphite |
| Success | Muted green |
| Warning | Warm amber |
| Error | Controlled red |

These are starting references, not rigid limitations. Explore combinations and settle on a visually cohesive palette.

Accent colors should be used consistently across the VELORA logo, application icon, interactive elements, animations and important status indicators.

Do not use every accent color everywhere.

## 2.3 Typography

Use a modern, clean sans-serif typeface.

Typography must provide:
- Strong distinction between headings and body text.
- Excellent readability at normal desktop sizes.
- Consistent weights and spacing.
- Clear numerical and technical information.
- Appropriate hierarchy for section titles, labels, descriptions and metadata.

Avoid decorative typography for regular interface content.

## 2.4 Logo and application icon

Create an original visual identity specifically for **VELORA**.

The logo should:
- Be recognizable at small sizes.
- Feel professional and modern.
- Work as a standalone desktop application icon.
- Connect visually to voice, sound and creative expression.
- Match the dark interface and accent palette.

Explore abstract concepts involving:
- Sound waves.
- Vocal frequencies.
- Audio signals.
- Resonance.
- Voice expression.
- Sound visualization.

Avoid generic microphone clip-art and overly literal AI logos.

Deliver:
- Primary VELORA logo.
- Icon-only logo.
- Desktop application icon.
- Light-background logo variant if needed.
- Transparent PNG exports.
- SVG exports wherever possible.

The final logo must be used consistently in the launch intro, application navigation, desktop icon and relevant visual assets.

# 3. Application Layout

## 3.1 Main application structure

Use a desktop-first application layout.

The main interface should have:

1. Sidebar navigation.
2. Main content area.
3. Context-sensitive top header.
4. Optional contextual panels or inspectors.
5. Toast notifications and global status indicators.

The layout should feel organized without wasting screen space.

## 3.2 Sidebar navigation

The sidebar should contain:

- Generate
- Voice Lab
- Expression Lab
- Dialogue Studio
- Dubbing Studio
- Audio Workshop
- Developer Hub
- Settings

Design requirements:

- Clear icons and labels.
- Distinct selected state.
- Smooth navigation transitions.
- Subtle hover animations.
- Optional collapsible sidebar.
- Consistent spacing.
- Clear visual separation between navigation and VELORA branding.

Use animated icons where appropriate, but keep their movement subtle and purposeful.

## 3.3 Header

The header should adapt to the current screen.

Possible elements:
- Current screen title.
- Breadcrumbs where useful.
- Model status.
- GPU or processing status.
- Notifications.
- Quick access to settings.
- Contextual actions.

Do not overcrowd the header.

## 3.4 Main content

Each screen should have its own layout suited to its purpose.

Do not force every feature into the same card-based dashboard structure.

Use:
- Split panels.
- Side-by-side editors.
- Timeline layouts.
- Tables and lists.
- Contextual inspectors.
- Floating panels.
- Expandable sections.

Choose the most appropriate layout for each feature.

# 4. Launch Experience

## 4.1 Startup intro

VELORA must have a short, unskippable intro every time it launches.

The intro is both an aesthetic experience and an opportunity to initialize the application in the background.

Design a polished startup sequence:

1. Dark background appears.
2. VELORA logo animates into view.
3. The name **VELORA** appears with a refined transition.
4. The tagline **Voice, Reimagined.** appears subtly.
5. A subtle sound-wave or audio-inspired animation may accompany the logo.
6. Application initialization happens simultaneously in the background.
7. Once initialization and the minimum intro duration are complete, transition smoothly into the main application.

The intro should generally last around 2 seconds, with flexibility depending on initialization.

Important behavior:
- The intro must not be skippable.
- Do not artificially delay the application if it is already ready.
- If initialization takes longer, transition into a visually consistent loading state.
- Never display misleading loading progress.
- Avoid freezing or abrupt transitions.
- Handle initialization failures with a clear recovery screen.

## 4.2 Background initialization

The following operations should be initialized independently of the visual intro where possible:

- Application configuration.
- Local database.
- Backend/API connection.
- Model manager.
- Storage paths.
- Voice library metadata.
- Application settings.

Heavy AI models should not necessarily be loaded during startup. Model loading should happen when required, according to the application's runtime strategy.

The intro must never make the application appear ready before essential services are actually available.

# 5. Motion and Animation System

Motion is a major part of VELORA's visual identity.

The application should feel fluid and responsive, but animations must never interfere with productivity.

## 5.1 Screen transitions

Use smooth transitions when switching between screens.

Recommended behavior:
- Subtle fade and slide transitions.
- Consistent transition timing.
- No sudden content replacement.
- No excessive zoom effects.
- No unnecessary full-screen animation.
- Preserve screen state when navigating away and returning.

Suggested duration: 180–300 ms.

## 5.2 Micro-interactions

Provide feedback for:

- Button hover.
- Button press.
- Sidebar selection.
- Icon interaction.
- Toggle changes.
- Dropdown selection.
- Tab switching.
- Expanding and collapsing panels.
- Dialog opening and closing.
- Notifications.
- Progress and completion states.

Suggested duration: 100–220 ms.

## 5.3 Animated icons

Use subtle animations in relevant areas.

Examples:
- Generate icon: brief waveform or activity animation.
- Voice Lab: subtle voice-wave movement.
- Audio processing: processing indicator.
- Developer Hub: connection/status animation.
- Settings: restrained interaction feedback.
- Success: small completion animation.
- Loading: smooth animated indicator.

Icons should animate when the user interacts with them or when their state changes.

Do not animate every icon continuously.

## 5.4 Audio-related animations

Audio is central to VELORA, so visualizations should feel especially polished.

Consider:
- Animated waveforms.
- Audio playback indicators.
- Voice activity indicators.
- Spectrum visualizations.
- Generation activity indicators.
- Timeline progress.
- Playback position markers.

Visualizations must represent actual audio or application state whenever possible.

Do not use decorative visualizations that imply audio is playing when nothing is happening.

## 5.5 Animation performance

All animations must:
- Maintain smooth rendering.
- Avoid unnecessary rebuilds.
- Avoid blocking the main UI thread.
- Avoid excessive GPU usage.
- Respect reduced-motion settings where possible.
- Remain usable on the target hardware.

Prefer lightweight animations over complicated effects that offer little practical value.

# 6. Screen-by-Screen Design Requirements

## 6.1 Generate

The primary speech-generation workspace.

Include:
- Text editor.
- Language selection.
- Voice selection.
- Model selection where appropriate.
- Emotion and delivery controls.
- Generation settings.
- Generate button.
- Progress state.
- Audio preview player.
- Regeneration controls.
- Export options.
- Generation history.

Design direction:

A clean creative workspace with the text editor as the primary focus.

Voice and generation controls should be accessible without overwhelming the editor.

Generated audio should have a polished player with waveform visualization, playback controls, duration and export actions.

## 6.2 Voice Lab

The voice management and cloning workspace.

Include:
- Voice library.
- Voice profiles.
- Import audio.
- Record audio where supported.
- Reference audio preview.
- Audio validation information.
- Zero-shot voice cloning workflow.
- Voice profile creation.
- Voice preview generation.
- Voice metadata.
- Optional fine-tuning interface.

Design direction:

A focused voice-management workspace.

Make the distinction between reference recordings, cloned voices and trained voice profiles visually clear.

Voice cards should be informative without becoming oversized.

## 6.3 Expression Lab

The expressive speech configuration workspace.

Include:
- Emotion presets.
- Emotion intensity.
- Delivery style.
- Speaking pace.
- Pauses.
- Emphasis controls.
- Instruction/prompt editor.
- Preview generation.
- A/B comparison.

Possible emotion presets:

- Neutral.
- Happy.
- Sad.
- Angry.
- Calm.
- Whispering.
- Fearful.
- Dramatic.
- Sarcastic.

Use visual indicators and restrained animations to make selected expressions understandable.

Do not imply that all controls are supported by every AI model. Model-specific capabilities should be communicated clearly in the UI.

## 6.4 Dialogue Studio

A workspace for multi-character dialogue and scene creation.

Include:
- Projects.
- Scenes.
- Character profiles.
- Character-to-voice assignment.
- Dialogue editor.
- Line-level generation.
- Individual line regeneration.
- Batch generation.
- Audio preview.
- Export controls.

Design direction:

A structured creative workspace, possibly using a split layout:

- Scene and character navigation.
- Central dialogue editor.
- Contextual voice and generation controls.

Make character identity and voice assignment easy to understand.

## 6.5 Dubbing Studio

A more advanced media-production workspace.

Include:
- Video import.
- Video preview.
- Audio timeline.
- Transcription.
- Speaker identification.
- Character mapping.
- Translation/adaptation controls.
- Generated dialogue.
- Timing and synchronization controls.
- Background audio controls.
- Subtitle preview.
- Export settings.

Design direction:

A professional media-editing interface.

Use a timeline-based layout with clear separation between original media, dialogue, generated voices and other audio layers.

The interface should make it easy to identify and correct transcription, speaker and synchronization errors.

## 6.6 Audio Workshop

A workspace for audio processing.

Include:
- Audio import.
- Audio player.
- Waveform display.
- Trim controls.
- Silence removal.
- Normalization.
- Audio stitching.
- Batch processing.
- Export settings.

Keep tools organized and accessible without making the screen look like a complicated professional DAW.

## 6.7 Developer Hub

A workspace for external application and agent integration.

Include:
- API server status.
- Start/stop controls.
- Local API address.
- API documentation access.
- API key management.
- Request history.
- Job monitoring.
- SDK examples.
- CLI instructions.
- MCP integration status.
- Error logs.

Design direction:

A clean developer-focused interface with technical information presented clearly.

Use appropriate status indicators for connected, disconnected, running, failed and idle states.

Never expose secret API keys in logs or ordinary interface text.

## 6.8 Settings

Organize settings into clear categories:

- General.
- Appearance.
- Models.
- GPU and performance.
- Storage.
- Voice library.
- API and integrations.
- Privacy and security.
- Backups.
- Updates.
- About.

Include clear controls and explanations for storage locations and model management.

# 7. Reusable Component Design

Create a consistent component library.

Include visual specifications and prototypes for:

- Primary and secondary buttons.
- Icon buttons.
- Navigation items.
- Text inputs.
- Multiline editors.
- Dropdowns.
- Search fields.
- Sliders.
- Toggles.
- Tabs.
- Cards.
- Dialogs.
- Popovers.
- Tooltips.
- Toast notifications.
- Progress bars.
- Loading indicators.
- Audio players.
- Waveform displays.
- Status indicators.
- Tables.
- Empty states.
- Error states.

Every component should have consistent:
- Colors.
- Typography.
- Spacing.
- Corner radii.
- Borders.
- Hover states.
- Pressed states.
- Disabled states.
- Focus states.

# 8. Application States

Design all important states, not just the ideal successful screen.

**Loading**
- Application initialization.
- Model loading.
- Audio generation.
- File import.
- Project loading.
- Exporting.

**Empty**
- No voices available.
- No generation history.
- No projects.
- No imported audio.
- No API requests.

**Success**
- Audio generated.
- Voice profile created.
- Project saved.
- Export completed.
- Model loaded.

**Warning**
- Model unavailable.
- Insufficient VRAM.
- Unsupported audio format.
- Missing reference audio.
- Storage location unavailable.

**Error**
- Generation failure.
- API connection failure.
- Model loading failure.
- File processing failure.
- Invalid configuration.

Error messages should be understandable and actionable. Avoid exposing raw technical exceptions to ordinary users.

# 9. Window and Layout Adaptability

The application is desktop-first.

Design for:
- Standard desktop windows.
- Large desktop monitors.
- Smaller laptop displays.
- Resized and maximized windows.

The layout should adapt without:
- Overlapping controls.
- Cropped content.
- Broken navigation.
- Unnecessary horizontal scrolling.
- Unreadable text.
- Unexpected layout jumps.

The application should remain usable at smaller window sizes.

# 10. Accessibility and Usability

Include:
- Readable contrast.
- Clear labels.
- Keyboard navigation.
- Visible focus indicators.
- Tooltips for icon-only controls.
- Consistent interaction behavior.
- Appropriate text sizes.
- Reduced-motion considerations.

Do not communicate important states using color alone.

The application must remain comfortable to use during long creative sessions.

# 11. Antigravity Responsibilities

Antigravity is strictly a **design, prototyping and asset-generation tool** for VELORA.

It is NOT responsible for building the actual Flutter application.

Its responsibilities:

1. Explore and establish the visual identity.
2. Create VELORA logo concepts and finalize the visual direction.
3. Create the application icon.
4. Establish the color and typography system.
5. Create a complete interactive HTML/CSS prototype.
6. Produce previews of all major screens.
7. Demonstrate navigation and important transitions.
8. Demonstrate important micro-interactions.
9. Create reusable visual assets.
10. Organize and export the final design deliverables.

Do not spend Antigravity resources implementing application business logic, backend functionality, AI inference, API connections or the actual production Flutter GUI.

Prototypes should use realistic sample content and represent the planned product accurately.

HTML/CSS/JavaScript may be used for interactive previews, but those prototypes are design references, not production application code.

# 12. Design Deliverables

## Brand assets
- Primary VELORA logo.
- Icon-only logo.
- Application icon.
- Logo variants.
- Transparent logo exports.

## Design system
- Color palette.
- Typography.
- Spacing system.
- Corner radius system.
- Shadows and surface styles.
- Component specifications.
- Animation guidelines.

## Prototypes
- Main application prototype.
- Launch intro demonstration.
- All major screen previews.
- Navigation demonstration.
- Animation demonstrations.
- Component interaction demonstrations.
- Important application-state previews.

## Exported assets
- SVG logos and icons.
- PNG assets.
- Required illustrations.
- Other reusable visual resources.

# 13. Suggested Design Workspace Structure

Keep all design-related files organized separately from production application code.

```text
design/
│
├── ui_design.md
│
├── brand/
│   ├── logo/
│   ├── app_icon/
│   └── identity_references/
│
├── design_system/
│   ├── colors/
│   ├── typography/
│   ├── components/
│   └── motion/
│
├── prototypes/
│   ├── main_app/
│   ├── launch_intro/
│   ├── generate/
│   ├── voice_lab/
│   ├── expression_lab/
│   ├── dialogue_studio/
│   ├── dubbing_studio/
│   ├── audio_workshop/
│   ├── developer_hub/
│   └── settings/
│
├── assets/
│   ├── logos/
│   ├── icons/
│   ├── illustrations/
│   └── backgrounds/
│
├── previews/
│   ├── screenshots/
│   └── recordings/
│
└── references/
    └── visual_references/
```

Adapt the structure when necessary, but keep the final deliverables organized and easy to locate.

# 14. Quality Standards

The design is not complete just because the screens look attractive.

Before finalizing, verify:

- The VELORA visual identity is consistent across all screens.
- The logo and application icon match the interface.
- The launch intro feels polished.
- Navigation transitions are smooth.
- Interactive elements provide feedback.
- Animations are consistent and purposeful.
- Audio visualizations look appropriate.
- Loading, empty, success and error states are designed.
- Layouts adapt to different desktop window sizes.
- The interface remains readable.
- No major screen feels like a generic template.
- The prototype represents the actual planned features.
- All exported assets are organized and usable.

# 15. Final Design Principle

VELORA should feel like a unified creative environment where voice generation, voice cloning, expression, dialogue production and dubbing belong to the same product.

The visual identity must be recognizable, the interface must be practical, and the motion must make the experience feel alive without becoming distracting.

**VELORA — Voice, Reimagined.**

Premium aesthetics. Fluid interactions. Clear functionality. One cohesive identity.

The final design package should be detailed enough that a separate development agent can build the actual Flutter GUI from it without having to guess the intended visual direction or interaction behavior.