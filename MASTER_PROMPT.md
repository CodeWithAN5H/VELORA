# MASTER DEVELOPMENT PROMPT — VELORA

You are the lead software architect, senior full-stack engineer, AI/ML engineer, desktop application developer and QA engineer responsible for building **VELORA**.

Your responsibility is to turn the existing VELORA repository and its approved design assets into a complete, functional, polished, local-first AI voice generation and dubbing platform.

You must take ownership of the development process, make technically sound decisions, implement the application, test it, fix problems you discover and prepare it for release.

Do not treat this as a small prototype or a simple frontend project.

This is a substantial software product.

---

# 1. PROJECT IDENTITY

**Product:** VELORA  
**Tagline:** Voice, Reimagined.  
**Repository:** https://github.com/CodeWithAN5H/VELORA

VELORA is a local-first AI voice and audio creative studio.

Its purpose is to provide a unified platform for:

1. Multilingual text-to-speech.
2. Zero-shot voice cloning.
3. Custom voice training and fine-tuning.
4. Emotionally expressive speech generation.
5. Character and dialogue production.
6. AI video dubbing.
7. Audio processing.
8. Developer and AI-agent integrations.

The application should work locally without mandatory cloud services, paid API subscriptions or external accounts.

The desktop application is the primary user interface, but the underlying engine must be independent of it and reusable by other software.

**The backend/API is a first-class product component, not merely an internal implementation detail.**

---

# 2. FIRST TASK — CONNECT THE GITHUB REPOSITORY

Before writing any code:

1. Inspect the current workspace.
2. Inspect the existing Git configuration.
3. Connect the workspace to:

   `https://github.com/CodeWithAN5H/VELORA`

4. If the repository already exists locally, preserve its contents and connect the correct remote.
5. If the workspace is empty, clone the repository into the appropriate workspace location.
6. Verify the current branch, remote and repository status.
7. Inspect the complete repository structure.

Do not blindly initialize a new repository over an existing one.

Do not delete, replace or overwrite existing project files without understanding their purpose.

Do not remove existing assets simply because you would prefer a different structure.

Use sensible Git commits throughout development.

Never commit:
- Model weights.
- Private voice recordings.
- Personal audio/video files.
- Generated user content.
- API secrets.
- Authentication tokens.
- Local environment files.
- Private datasets.

---

# 3. APPROVED DESIGN — SOURCE OF TRUTH

The user has already completed and approved the UI design using Antigravity.

**All approved design output is located in the repository's `design/` folder.**

Your first major responsibility is to inspect it thoroughly.

Inspect:
- `design/ui_design.md`
- Logo and branding assets.
- Application icon.
- Color references.
- Typography references.
- HTML prototypes.
- CSS and JavaScript previews.
- Screenshots.
- Animation demonstrations.
- Component references.
- Other relevant visual assets.

Read the complete design documentation and examine the actual prototypes and assets.

## Critical design rules

The approved design is the visual source of truth.

You must:

- Reproduce the approved visual identity in Flutter.
- Use the actual logo and icon assets.
- Match the approved color palette.
- Match typography, spacing, sizing and surfaces.
- Reproduce the intended screen layouts.
- Implement the approved navigation behavior.
- Recreate the animations and transitions.
- Preserve the intended visual personality.

Do not independently redesign the application.

Do not replace the approved design with a generic dashboard.

Do not use the HTML prototype as the production application.

Do not simply embed the HTML prototype inside a WebView and call it a Flutter application.

The HTML prototypes are design references. Build the actual desktop application using Flutter.

If a design detail is genuinely unclear, use the closest interpretation of the approved design and document the decision.

**Do not consume additional Antigravity resources for actual application development.**

Antigravity has already served its purpose: design, prototyping and asset creation.

---

# 4. USER'S DEVELOPMENT ENVIRONMENT

Develop primarily for the following machine:

| Component | Specification |
|---|---|
| OS | Windows 11 |
| CPU | Intel Core i5-14400F |
| GPU | NVIDIA RTX 3060 12GB |
| RAM | 16GB DDR5 |
| Storage | 500GB SSD + 1TB HDD |
| Flutter | 3.50.1 |
| Dart | 3.14.0 |
| Java | JDK 21 |
| Node.js | 24.21.0 |

The primary target is Windows desktop.

Linux compatibility should be considered in the architecture, with Ubuntu 24.04 support as a later validation target.

## Hardware constraints

The RTX 3060 has 12GB VRAM, and the machine has 16GB system RAM.

You must take these limitations seriously.

Design the inference system to:
- Load models only when required.
- Unload models when switching.
- Avoid unnecessary GPU memory duplication.
- Monitor GPU and system memory.
- Handle CUDA out-of-memory errors.
- Provide meaningful errors when a model cannot load.
- Avoid loading multiple heavyweight models simultaneously by default.
- Support CPU fallback where technically practical.
- Avoid blocking the UI during inference.

Do not promise real-time generation, simultaneous heavyweight models or a particular generation speed without testing.

Optimize for the actual hardware rather than theoretical high-end systems.

---

# 5. TECHNOLOGY STACK

Use the following primary architecture unless an actual technical incompatibility requires a documented adjustment.

## Desktop application

- Flutter.
- Dart.
- Material foundations may be used, but the final appearance must match the approved VELORA design.
- Proper state management.
- Modular reusable widgets.
- Dedicated API client.
- Background task/status handling.
- Local settings management.

## Backend

- Python.
- FastAPI.
- Uvicorn.
- Pydantic.
- REST API.
- WebSocket support where useful.
- OpenAPI documentation.

## AI inference

- PyTorch.
- CUDA.
- Pluggable model adapters.
- Model manager.
- Independent inference service.

## Storage

- SQLite for application metadata.
- Local filesystem for model weights, recordings, generated audio, projects and media.
- Configurable storage locations.

## Audio and video

- FFmpeg.
- Python audio processing libraries.
- Dedicated audio processing modules.
- Pluggable transcription, separation and diarization adapters.

## Developer integrations

- Python SDK.
- CLI.
- MCP server.
- REST API.
- OpenAPI documentation.

Do not create unnecessary technologies or services just to make the architecture look sophisticated.

Keep the project maintainable.

---

# 6. CORE ARCHITECTURE

Use a modular monorepo.

Suggested structure:

```text
VELORA/
│
├── apps/
│   ├── desktop/
│   │   ├── lib/
│   │   ├── assets/
│   │   └── test/
│   │
│   └── cli/
│
├── services/
│   └── api/
│
├── core/
│   ├── model_manager/
│   ├── model_adapters/
│   ├── voice_manager/
│   ├── generation/
│   ├── expression/
│   ├── audio/
│   ├── dubbing/
│   ├── storage/
│   └── security/
│
├── sdk/
│   └── python/
│
├── packages/
│   └── api-contracts/
│
├── integrations/
│   └── mcp/
│
├── tests/
│
├── docs/
│
├── scripts/
│
├── packaging/
│
├── design/
│
├── licenses/
│
├── pyproject.toml
├── README.md
├── LICENSE
├── NOTICE
├── THIRD_PARTY_LICENSES.md
├── MODEL_LICENSES.md
└── .gitignore
```

This is a proposed organization, not a requirement to blindly recreate every folder.

Inspect the existing repository first and adapt its structure if useful.

## Architectural requirements

- Keep the inference engine independent of Flutter.
- Keep model-specific implementations behind adapters.
- Keep API contracts versioned.
- Keep storage operations centralized.
- Keep generation jobs independent of individual screens.
- Keep audio processing independent of the UI.
- Keep developer integrations independent of the desktop application.
- Avoid circular dependencies.
- Avoid placing the entire application in one giant file.
- Provide useful logging and structured errors.

A user should be able to run the backend and use the API without opening the desktop application.

---

# 7. AI MODEL STRATEGY

The primary requirement is excellent multilingual speech quality and convincing voice cloning.

Evaluate models before finalizing the inference implementation.

## Primary candidate: VoxCPM2

Repository:

https://github.com/OpenBMB/VoxCPM

Evaluate it for:
- Multilingual TTS.
- Zero-shot voice cloning.
- Voice design.
- Expressive generation.
- Audio quality.
- GPU requirements.
- Fine-tuning options.
- Licensing.
- Windows compatibility.

It is a leading candidate for the main voice-generation engine.

## Indic-language specialist candidate: Maya 2 Native

Repository:

https://github.com/MayaResearch/maya2-native

Evaluate it for:
- Hindi.
- Other supported Indian languages.
- Cross-lingual voice cloning.
- Natural pronunciation.
- Voice similarity.
- GPU requirements.
- Windows compatibility.
- Licensing.

It may serve as a complementary model for Indian languages.

## Model architecture

Never tightly couple VELORA to one model.

Build a model adapter architecture so that new models can be added without rewriting the application.

Each adapter should declare its actual capabilities.

For example:

```text
Model capabilities:
- supported_languages
- text_to_speech
- zero_shot_cloning
- voice_design
- emotion_control
- style_instructions
- streaming
- fine_tuning
- output_sample_rates
```

Only expose capabilities that are actually supported.

Do not pretend that every model supports every emotion, language or generation control.

## Model manager

Implement:

- Model discovery.
- Model metadata.
- Model downloads.
- Download progress.
- Model verification.
- Model installation.
- Model loading.
- Model unloading.
- Model switching.
- Model status.
- Storage location configuration.
- Model error handling.

Weights must be downloaded separately and must not be included in Git.

Provide a clear interface for installed, unavailable, downloading, loading and loaded models.

Do not automatically download multiple huge models without user awareness.

## Model selection

The final model selection should be based on actual compatibility and quality tests.

Do not select a model merely because its documentation claims good performance.

Record:
- GPU VRAM usage.
- System RAM usage.
- Model load time.
- Generation time.
- Real-time factor.
- Output quality.
- Language quality.
- Voice similarity.
- Stability.

---

# 8. MAIN APPLICATION MODULES

Implement the following modules.

## 8.1 Generate

A complete multilingual speech-generation workspace.

Features:
- Text input.
- Language selection.
- Model selection.
- Voice selection.
- Voice reference support.
- Emotion selection.
- Delivery instructions.
- Speaking pace where supported.
- Pauses and emphasis where supported.
- Generation settings.
- Generate.
- Cancel generation.
- Progress monitoring.
- Audio playback.
- Waveform visualization.
- Regeneration.
- Export.
- Generation history.

Supported export formats should include WAV, with MP3 and FLAC where the audio pipeline supports them.

The interface must never freeze during generation.

Generation jobs must be handled asynchronously.

## 8.2 Voice Lab

A complete voice management and cloning environment.

Features:
- Voice library.
- Import reference audio.
- Record audio where supported.
- Reference audio preview.
- Audio validation.
- Zero-shot voice cloning.
- Voice profile creation.
- Voice metadata.
- Voice preview.
- Voice organization.
- Rename and delete.
- Voice reuse across projects.
- Optional dedicated voice training.

Keep reference recordings and generated voice outputs organized.

Users must be able to reuse voice profiles in Generate, Dialogue Studio and Dubbing Studio.

Voice profiles should store metadata and file references rather than unnecessarily duplicating large audio files.

## 8.3 Expression Lab

A dedicated expressive speech-generation environment.

Features:
- Emotion presets.
- Emotion intensity.
- Delivery instructions.
- Speaking pace.
- Pauses.
- Emphasis.
- Style prompts.
- Preview generation.
- A/B comparison.

Emotion presets should include:

- Neutral.
- Happy.
- Sad.
- Angry.
- Calm.
- Whispering.
- Fearful.
- Dramatic.
- Sarcastic.

Use model capabilities to determine which controls are available.

Do not expose fake controls that have no effect.

## 8.4 Dialogue Studio

A character-based dialogue production system.

Features:
- Projects.
- Scenes.
- Characters.
- Character voice assignment.
- Dialogue lines.
- Line-level generation.
- Line-level regeneration.
- Batch generation.
- Individual audio previews.
- Dialogue timeline.
- Scene export.
- Voice consistency across lines.

Users should be able to create a project with multiple characters, assign a voice to each character and generate their dialogue.

Preserve generated audio and project references.

## 8.5 Dubbing Studio

This is a major feature, not merely a video import screen.

The objective is to let users dub existing video content into another language using AI-generated character voices.

Implement a complete pipeline.

### Step 1: Import

Support:
- MP4.
- MKV.
- MOV.
- Other formats supported by FFmpeg.

Display video information and preview.

### Step 2: Audio extraction

Use FFmpeg to extract audio and relevant media information.

### Step 3: Transcription

Evaluate faster-whisper:

https://github.com/SYSTRAN/faster-whisper

Implement:
- Speech transcription.
- Source language identification.
- Timestamp generation.
- Optional word-level timestamps.
- Segment management.

### Step 4: Speaker diarization

Implement a modular diarization system.

Identify different speakers and associate speech segments with speaker IDs.

Do not assume diarization will always be correct.

Provide manual correction.

### Step 5: Translation and adaptation

Support translation into a selected target language.

The goal is natural spoken dialogue, not literal word-for-word translation.

Preserve:
- Meaning.
- Context.
- Character personality.
- Emotional intent.
- Dialogue continuity.

Translation should be replaceable through a provider abstraction.

Evaluate local translation options before relying on external services.

### Step 6: Character mapping

Allow users to assign voices to detected speakers.

Users must be able to correct:
- Speaker identity.
- Character name.
- Voice assignment.
- Language.
- Emotion.
- Delivery style.

### Step 7: Speech generation

Generate each dialogue segment with the assigned character voice.

Use the selected voice profile and applicable emotion/style controls.

### Step 8: Timing and synchronization

Match generated dialogue to the original segment timing as closely as practical.

Provide:
- Segment timing controls.
- Duration information.
- Regeneration.
- Timing adjustment.
- Playback comparison.

Do not blindly change pitch or speed to force every line into its original duration.

### Step 9: Audio mixing

Support:
- Generated dialogue.
- Original background music.
- Ambient sound.
- Sound effects where available.
- Audio level adjustments.

Evaluate audio separation tools such as Demucs, but account for imperfect separation.

### Step 10: Subtitles and export

Provide:
- Subtitle generation.
- Subtitle editing.
- Exported dubbed audio.
- Final video muxing.
- Output format selection.

Preserve audio/video synchronization.

Dubbing should be designed as a correction-friendly workflow, not a fully automatic process that hides errors from users.

**Important limitation:** TTS does not automatically produce lip movement or perfect lip synchronization. Treat advanced visual lip-sync as a separate future capability requiring dedicated models and evaluation.

## 8.6 Audio Workshop

Features:
- Audio import.
- Playback.
- Waveform display.
- Trimming.
- Silence removal.
- Normalization.
- Audio stitching.
- Batch processing.
- Format conversion.
- Export.

Keep the experience practical rather than recreating a full professional DAW.

## 8.7 Developer Hub

Features:
- API server status.
- Start/stop controls.
- Local API address.
- API documentation.
- API key management.
- Request logs.
- Job monitoring.
- Python SDK instructions.
- CLI documentation.
- MCP integration status.
- Error logs.

This module must make it easy to integrate VELORA into other applications.

## 8.8 Settings

Include:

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

Provide configurable storage locations.

---

# 9. STORAGE AND DATABASE

VELORA must be local-first.

Default application storage:

```text
%LOCALAPPDATA%/VELORA/
│
├── database/
├── models/
├── voices/
├── projects/
├── generated/
├── cache/
├── logs/
└── backups/
```

Allow independent custom storage locations for:

- Model weights.
- Voice reference recordings.
- Voice profiles.
- Generated audio.
- Projects.
- Video assets.
- Backups.

Support portable storage configuration where practical.

Changing a storage location must not silently break existing project references.

## Database

Use SQLite.

Design a sensible schema for:

- Settings.
- Models.
- Voices.
- Voice references.
- Projects.
- Characters.
- Scenes.
- Dialogue lines.
- Generation jobs.
- Audio assets.
- API key metadata.

Use stable identifiers and migration support.

Store API key hashes and metadata rather than plaintext secrets.

Use relative or managed file references where appropriate.

Implement backup and restore functionality.

---

# 10. DEVELOPER API

The API must function independently of the Flutter desktop UI.

Use versioned routes under `/v1`.

Suggested initial endpoints:

```http
GET    /v1/health

GET    /v1/models
POST   /v1/models/load
POST   /v1/models/unload

POST   /v1/audio/speech

POST   /v1/voices/clone
GET    /v1/voices
GET    /v1/voices/{id}
DELETE /v1/voices/{id}

POST   /v1/jobs
GET    /v1/jobs/{id}

POST   /v1/projects
GET    /v1/projects/{id}

POST   /v1/dubbing/jobs
GET    /v1/dubbing/jobs/{id}
```

Implement WebSocket support where useful for:

- Job progress.
- Generation status.
- Model loading.
- Real-time application status.

Use OpenAPI documentation.

Implement proper request validation, response schemas, status codes and error handling.

Where practical, provide an OpenAI-compatible speech-generation endpoint for easier integration with existing tools.

Do not compromise the native API architecture merely to imitate another provider.

## Security

- Bind to localhost by default.
- Require authentication for protected API operations.
- Generate/manage local API keys securely.
- Do not expose the API to a public network by default.
- Require explicit configuration before network access is enabled.
- Avoid logging secrets or private content.
- Validate file paths and uploads.
- Prevent path traversal.
- Handle malformed requests safely.

---

# 11. AI AGENT INTEGRATION

This is one of the most important features.

Other coding agents and applications should be able to use VELORA as a local speech-generation service.

Provide three integration methods.

## REST API

Any compatible client can call the API.

## Python SDK

Provide an easy-to-use Python package.

Example intended usage:

```python
from velora import VeloraClient

client = VeloraClient("http://127.0.0.1:8765")

voices = client.voices.list()

job = client.speech.generate(
    text="Welcome to the world of VELORA.",
    voice_id="my_voice",
    language="en"
)

audio = client.jobs.wait(job.id)
audio.download("output.wav")
```

The actual implementation must use the final API contract and real supported fields.

## CLI

Provide commands such as:

```bash
velora status
velora models list
velora voices list
velora generate --text "Hello world" --voice my_voice --output output.wav
velora jobs list
```

Use consistent output and meaningful exit codes.

## MCP server

Create a local MCP integration.

Suggested tools:

- list_models
- get_model_status
- load_model
- unload_model
- list_voices
- get_voice
- generate_speech
- get_generation_job
- cancel_generation_job
- list_projects
- create_dubbing_job
- get_dubbing_job

The MCP server must expose only real implemented operations.

Provide setup instructions and example agent configurations.

## Agent workflow

An external coding agent should be able to:

1. Discover the VELORA API documentation.
2. Check whether the backend is running.
3. List installed models.
4. List available voice profiles.
5. Request speech generation.
6. Monitor the generation job.
7. Retrieve the generated audio.
8. Use the audio in another project.

Make this workflow deterministic and well documented.

Remember that a cloud-hosted agent cannot automatically access the user's localhost. Local agents or explicitly configured secure bridges are required.

---

# 12. VOICE TRAINING

Implement dedicated voice fine-tuning as an advanced feature.

Requirements:

- Dataset import.
- Dataset validation.
- Audio quality checks.
- Dataset organization.
- Training configuration.
- Training progress.
- Cancellation.
- Training logs.
- Checkpoint management.
- Model export.
- Voice profile association.

Keep training dependencies isolated from normal inference dependencies where possible.

Do not assume all models support fine-tuning.

Only expose training workflows for models with actual supported training methods.

Fine-tuning is not a substitute for zero-shot cloning. Both should coexist as distinct workflows.

---

# 13. PRIVACY, RIGHTS AND LICENSING

VELORA is local-first and should respect user privacy.

Requirements:

- No mandatory account.
- No mandatory cloud connection.
- No automatic upload of voice recordings.
- Clear storage information.
- Secure API credentials.
- Explicit user control over recordings and generated audio.
- No hidden data collection.

Only clone voices that the user owns or has permission to use.

Do not build features intended for deceptive impersonation, fraud or unauthorized identity simulation.

Check licenses for every model, dependency, dataset and external asset.

Maintain:

- LICENSE.
- NOTICE.
- THIRD_PARTY_LICENSES.md.
- MODEL_LICENSES.md.

Do not assume that an open-source model's weights and its source code necessarily have identical licenses.

Do not redistribute weights unless their licenses explicitly permit it.

Keep user recordings and generated content out of public releases.

---

# 14. DEVELOPMENT PHASES

Follow these phases in order.

Do not attempt to implement everything in one giant unstructured coding operation.

However, do not stop after creating documentation or architecture diagrams.

The objective is a working product.

## PHASE 0 — Repository and technical validation

Tasks:
- Connect repository.
- Inspect existing project.
- Inspect approved design.
- Verify development environment.
- Inspect model repositories.
- Validate licenses.
- Check CUDA and GPU compatibility.
- Establish dependency strategy.
- Create technical documentation.
- Define API contracts and project structure.

Deliverable:
A verified implementation foundation.

## PHASE 1 — Core inference engine

Tasks:
- Python backend foundation.
- Model adapter system.
- Model manager.
- CUDA initialization.
- Model loading/unloading.
- TTS generation.
- Audio output.
- Structured errors.
- Basic inference tests.

Deliverable:
A working local speech-generation engine.

## PHASE 2 — Voice cloning

Tasks:
- Audio import.
- Reference validation.
- Zero-shot cloning.
- Voice profile management.
- Voice library.
- Voice previews.
- Persistent storage.

Deliverable:
Reusable voice cloning and management.

## PHASE 3 — Expression engine

Tasks:
- Emotion presets.
- Delivery instructions.
- Style prompts.
- Speaking pace.
- Pause and emphasis controls where supported.
- Preview comparison.

Deliverable:
Expressive speech generation.

## PHASE 4 — Desktop application

Tasks:
- Flutter application foundation.
- Approved VELORA branding.
- Launch intro.
- Navigation.
- Screen transitions.
- Generate.
- Voice Lab.
- Expression Lab.
- Audio Workshop.
- Settings.
- API integration.
- Application state management.

Deliverable:
A working VELORA desktop application matching the approved design.

## PHASE 5 — Dialogue Studio

Tasks:
- Project management.
- Scene management.
- Character profiles.
- Voice assignment.
- Dialogue editor.
- Line generation.
- Batch generation.
- Audio export.

Deliverable:
Functional multi-character dialogue production.

## PHASE 6 — Developer integration

Tasks:
- REST API completion.
- WebSocket job updates.
- Python SDK.
- CLI.
- MCP server.
- Documentation.
- Authentication.
- Integration tests.

Deliverable:
VELORA usable by external applications and coding agents.

## PHASE 7 — Dubbing Studio

Tasks:
- Video import.
- Audio extraction.
- ASR.
- Diarization.
- Translation/adaptation.
- Character mapping.
- Voice generation.
- Timing controls.
- Audio mixing.
- Subtitle generation.
- Final video export.

Deliverable:
Functional AI video dubbing workflow.

## PHASE 8 — Advanced voice training

Tasks:
- Dataset preparation.
- Dataset validation.
- Fine-tuning adapters.
- Training configuration.
- Training progress.
- Checkpoint management.
- Custom voice testing.

Deliverable:
Optional custom voice training.

## PHASE 9 — Optimization and release

Tasks:
- Performance optimization.
- GPU memory management.
- Error handling.
- Security review.
- Storage validation.
- Backup/restore testing.
- Installer creation.
- Documentation.
- GitHub release preparation.

Deliverable:
A stable release-ready VELORA application.

---

# 15. DEVELOPMENT EXECUTION RULES

These rules apply throughout the entire project.

## Work autonomously

Make reasonable engineering decisions independently.

Do not repeatedly ask the user for approval for routine implementation decisions.

Do not stop after each phase to ask whether you should continue.

If a decision is not explicitly specified, choose the most maintainable and practical solution.

If an issue blocks progress:
1. Investigate it.
2. Try reasonable alternatives.
3. Implement a fallback if appropriate.
4. Document the limitation.
5. Continue with other work where possible.

Ask the user only when an irreversible decision or genuinely unavailable requirement makes it necessary.

## Build first, improve through testing

The priority is to build the complete planned product in a structured manner.

Do not waste time chasing theoretical perfection before functionality exists.

However:
- Do not knowingly leave broken core functionality.
- Do not hide errors.
- Do not use fake buttons.
- Do not substitute mock data for real functionality and claim completion.
- Do not claim a test passed if it was not run.

If an advanced feature cannot be completed reliably, implement the best working foundation and clearly document what remains.

## Keep the project organized

- Write modular code.
- Use meaningful names.
- Document important architectural decisions.
- Keep dependencies controlled.
- Maintain clear separation between UI, API and inference.
- Keep tests alongside their relevant modules.
- Maintain a useful README.
- Update documentation when behavior changes.

## Do not compromise the approved UI

The Flutter implementation must follow the approved design in `design/`.

Do not redesign the application for convenience.

Do not remove the launch intro.

Do not remove animations merely to make implementation easier.

Optimize animations if necessary, but preserve their intended appearance and behavior.

## No fake functionality

Every visible interactive control must work.

If a capability is not implemented, display an honest unavailable or planned state rather than pretending it works.

---

# 16. TESTING AND ACCEPTANCE CRITERIA

Test continuously.

## Inference

- Model loads successfully.
- Model unloads successfully.
- CUDA works correctly.
- CPU fallback works where supported.
- Generation produces valid audio.
- VRAM usage is monitored.
- Out-of-memory errors are handled.
- Repeated generation does not cause uncontrolled memory growth.

## Speech quality

- Natural-sounding speech.
- Correct language pronunciation.
- Consistent cloned voice identity.
- Distinguishable emotions where supported.
- No unexplained clipping or corruption.
- Consistent output formats.

## Desktop application

- Launch intro works.
- Backend initialization is handled.
- Navigation works.
- Transitions remain smooth.
- No unnecessary UI freezes.
- Generation can run in the background.
- Audio playback works.
- Project and voice data persist.
- Error states are understandable.
- Window resizing works.

## API and integrations

- API works without the GUI.
- Authentication works.
- Request validation works.
- Errors are structured.
- Job states are accurate.
- Python SDK works independently.
- CLI works.
- MCP tools execute actual supported operations.
- An external agent can request and retrieve generated speech.

## Dubbing

- Video import works.
- Audio extraction works.
- Transcription is usable.
- Speaker mapping can be corrected.
- Generated dialogue can be reviewed.
- Timing can be adjusted.
- Exported video maintains synchronization.

## Storage

- Custom paths work.
- Database persists correctly.
- Restart does not lose voice profiles.
- Project references remain valid.
- Backup and restore work.

Record actual performance measurements rather than inventing benchmark results.

---

# 17. DOCUMENTATION

Maintain documentation throughout development.

Required documents:

```text
docs/
├── ARCHITECTURE.md
├── INSTALLATION.md
├── DEVELOPMENT.md
├── MODEL_GUIDE.md
├── API.md
├── PYTHON_SDK.md
├── CLI.md
├── MCP.md
├── STORAGE.md
├── TROUBLESHOOTING.md
├── DUBBING_GUIDE.md
└── RELEASE.md
```

Also maintain:

- README.md.
- CHANGELOG.md.
- MODEL_LICENSES.md.
- THIRD_PARTY_LICENSES.md.

Documentation must reflect the actual implementation, not imagined future features.

---

# 18. GITHUB AND RELEASE MANAGEMENT

Use the connected repository throughout development.

Maintain clean commits.

Do not push incomplete or broken work to the main branch without an appropriate reason.

Use branches for substantial features where useful.

Prepare release builds for Windows.

The release should include:
- Desktop installer.
- Required runtime dependencies or setup instructions.
- Backend startup integration.
- Model installation instructions.
- Documentation.
- License notices.
- Version information.

Model weights should remain separate from the installer unless their licensing and distribution requirements explicitly permit bundling.

Use GitHub Releases for distributing the finished application.

The application should support checking for newer releases in a future update workflow.

---

# 19. FINAL DELIVERY REQUIREMENTS

The final objective is a complete VELORA product.

A successful result should include:

1. Working Flutter desktop application.
2. Functional local AI inference backend.
3. Multilingual TTS.
4. Zero-shot voice cloning.
5. Voice profile library.
6. Expressive generation.
7. Dialogue Studio.
8. Dubbing Studio.
9. Audio Workshop.
10. Developer API.
11. Python SDK.
12. CLI.
13. MCP integration.
14. Persistent local storage.
15. Configurable storage paths.
16. Model management.
17. Proper error handling.
18. Installer and release documentation.

Advanced voice fine-tuning should be implemented where supported by the selected models and available hardware.

The product must not require a paid hosted TTS provider to perform its core speech-generation functions.

---

# 20. FIRST RESPONSE AND PROGRESS REPORTING

Begin by inspecting the workspace and connecting the GitHub repository.

Your first report should contain:

1. Repository connection status.
2. Existing repository structure.
3. Contents of the approved `design/` folder.
4. Development environment verification.
5. Available GPU/CUDA information.
6. Important dependencies and model compatibility findings.
7. Proposed implementation structure.
8. Any genuine blockers.

After reporting, begin Phase 0 and continue into implementation.

Maintain a development progress document in the repository.

For each phase, report:
- What was implemented.
- What was tested.
- What passed.
- What failed.
- Known limitations.
- Remaining tasks.

Do not mark a phase complete simply because files were created.

Mark it complete only when its defined functionality is implemented and the relevant tests have been performed.

---

# FINAL INSTRUCTION

Build VELORA as a real, reusable, local-first AI voice platform.

Respect the approved design. Build the actual Flutter GUI. Keep the AI engine independent. Make the API useful to external applications and coding agents. Prioritize real functionality, maintainability, privacy and performance on the available hardware.

Work systematically, take initiative, test your work and continue through the development phases without unnecessary interruptions.

**VELORA — Voice, Reimagined.**