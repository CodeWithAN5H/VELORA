/* ============================================================================
   VELORA — Screen Templates & Realistic Studio Sample Data
   ============================================================================ */

window.VELORA_DATA = {
  meta: {
    generate: { title: 'Generate', crumb: 'Create / Speech Workspace' },
    voice_lab: { title: 'Voice Lab', crumb: 'Create / Voice Library & Cloning' },
    expression_lab: { title: 'Expression Lab', crumb: 'Create / Prosody & Emotion' },
    dialogue_studio: { title: 'Dialogue Studio', crumb: 'Production / Echoes of Atacama · Scene 02' },
    dubbing_studio: { title: 'Dubbing Studio', crumb: 'Production / Midnight_Signal_Trailer.mp4' },
    audio_workshop: { title: 'Audio Workshop', crumb: 'Production / Mastering & Processing' },
    developer_hub: { title: 'Developer Hub', crumb: 'System / Local API & MCP Bridge' },
    settings: { title: 'Settings', crumb: 'System / Preferences' },
  },

  voices: [
    { id: 'elena', name: 'Elena — Documentary', initials: 'EL', color: '#6455E3', type: 'Cloned', badge: 'badge-accent', lang: 'English (US)', dur: '00:24.6', snr: '42.4 dB', rate: '48 kHz', lufs: '−16.8', notes: 'Warm, articulate documentary lead recorded on dry condenser chain.', verified: true },
    { id: 'clara', name: 'Clara — Studio Warm', initials: 'CL', color: '#0284C7', type: 'Trained', badge: 'badge-cyan', lang: 'English (UK)', dur: '09:18.0', snr: '46.1 dB', rate: '48 kHz', lufs: '−16.1', notes: 'Fine-tuned 40-epoch narration model for long-form audiobooks.', verified: true },
    { id: 'marcus', name: 'Marcus — Deep Host', initials: 'MA', color: '#059669', type: 'Cloned', badge: 'badge-accent', lang: 'English (US)', dur: '00:31.2', snr: '39.8 dB', rate: '48 kHz', lufs: '−15.9', notes: 'Measured baritone ideal for science explainers and podcasts.', verified: true },
    { id: 'soren', name: 'Soren — Calm Narrator', initials: 'SO', color: '#4F46E5', type: 'Trained', badge: 'badge-cyan', lang: 'English (EU)', dur: '06:44.0', snr: '44.5 dB', rate: '48 kHz', lufs: '−17.2', notes: 'Restrained pacing suited for meditation and late-night essays.', verified: true },
    { id: 'mika', name: 'Mika — Field Take', initials: 'MK', color: '#B45309', type: 'Reference', badge: 'badge-neutral', lang: 'Japanese', dur: '00:07.2', snr: '28.3 dB', rate: '24 kHz', lufs: '−21.4', notes: 'Short unprocessed field recording. Longer clean take recommended.', verified: false },
  ],

  history: [
    { id: 'h1', text: 'When silence settles across the observatory dome…', voice: 'Elena', dur: '00:11.4', time: '2m ago' },
    { id: 'h2', text: 'Thirty-four thousand kilometers above the desert floor…', voice: 'Marcus', dur: '00:09.2', time: '14m ago' },
    { id: 'h3', text: 'Welcome back. Tonight we trace the faintest signal ever…', voice: 'Clara', dur: '00:14.8', time: '1h ago' },
    { id: 'h4', text: 'Calibration complete. Begin primary optical sweep.', voice: 'Soren', dur: '00:05.6', time: '3h ago' },
  ],

  emotions: [
    { id: 'neutral', name: 'Neutral', desc: 'Balanced natural delivery' },
    { id: 'happy', name: 'Happy', desc: 'Brighter lift and smile' },
    { id: 'sad', name: 'Sad', desc: 'Lower energy, softer edge' },
    { id: 'angry', name: 'Angry', desc: 'Firm attack, tense cadence' },
    { id: 'calm', name: 'Calm', desc: 'Grounded, unhurried breath' },
    { id: 'whispering', name: 'Whispering', desc: 'Close intimate breathiness' },
    { id: 'fearful', name: 'Fearful', desc: 'Tighter tempo, fragile pitch' },
    { id: 'dramatic', name: 'Dramatic', desc: 'Weighted cinematic pauses' },
    { id: 'sarcastic', name: 'Sarcastic', desc: 'Dry inflection, wry timing' },
  ],

  dialogueLines: [
    { id: 'l1', char: 'Elena', voice: 'Elena — Documentary', color: '#7B6CF6', emotion: 'Calm', dur: '00:06.8', text: 'Look at the residual curve from Array Four. It repeats every eleven seconds — cleanly, without thermal drift.' },
    { id: 'l2', char: 'Marcus', voice: 'Marcus — Deep Host', color: '#38BDF8', emotion: 'Dramatic', dur: '00:04.2', text: 'That is not atmospheric scatter. Something tuned that carrier before it ever reached the ridge.' },
    { id: 'l3', char: 'Elena', voice: 'Elena — Documentary', color: '#7B6CF6', emotion: 'Whispering', dur: '00:03.9', text: 'Keep the secondary recorder rolling. Do not announce this channel yet.' },
    { id: 'l4', char: 'Narrator', voice: 'Clara — Studio Warm', color: '#34D399', emotion: 'Neutral', dur: '00:07.5', text: 'Outside, the desert wind dropped to nothing. Inside the control room, every status ring shifted to cyan.' },
  ],

  dubSegments: [
    { id: 'd1', spk: 'Speaker 1 · Elena', cls: 's1', start: 4, width: 22, src: 'When we built this observatory in Atacama, everyone promised us absolute silence.', tr: 'Cuando construimos este observatorio en Atacama, todos nos prometieron silencio absoluto.', sync: 'On sync (−0.04 s)', ok: true },
    { id: 'd2', spk: 'Speaker 2 · Marcus', cls: 's2', start: 30, width: 18, src: 'Yet the first spectrum plot showed a heartbeat buried inside the noise.', tr: 'Sin embargo, el primer espectro mostró un latido enterrado dentro del ruido.', sync: '+0.42 s long', ok: false },
    { id: 'd3', spk: 'Speaker 1 · Elena', cls: 's1', start: 53, width: 24, src: 'And once you hear that pattern clearly, you can never mistake it for static again.', tr: 'Y una vez que escuchas ese patrón con claridad, jamás vuelves a confundirlo con estática.', sync: 'On sync (+0.02 s)', ok: true },
    { id: 'd4', spk: 'Speaker 1 · Elena', cls: 's1', start: 81, width: 15, src: 'Listen closely. Here is take four.', tr: 'Escucha con atención. Aquí está la toma cuatro.', sync: 'On sync (0.00 s)', ok: true },
  ],

  apiLogs: [
    { id: 'req_84a1', method: 'POST', path: '/v1/audio/speech', status: 200, ms: '342 ms', model: 'velora-pro-1.7b', time: '19:41:18' },
    { id: 'req_84a0', method: 'GET', path: '/v1/voices', status: 200, ms: '12 ms', model: 'library-index', time: '19:40:52' },
    { id: 'req_83f9', method: 'POST', path: '/v1/dubbing/align', status: 202, ms: '89 ms', model: 'velora-align-v2', time: '19:38:04' },
    { id: 'req_83f8', method: 'POST', path: '/v1/audio/speech', status: 429, ms: '6 ms', model: 'queue-limit', time: '19:35:21' },
  ],

  settingsCats: [
    { id: 'general', label: 'General' },
    { id: 'appearance', label: 'Appearance' },
    { id: 'models', label: 'Models' },
    { id: 'gpu', label: 'GPU & Performance' },
    { id: 'storage', label: 'Storage' },
    { id: 'voices', label: 'Voice Library' },
    { id: 'api', label: 'API & Integrations' },
    { id: 'privacy', label: 'Privacy & Security' },
    { id: 'backups', label: 'Backups' },
    { id: 'updates', label: 'Updates' },
    { id: 'about', label: 'About' },
  ],
};

window.VELORA_SCREENS = {
  renderStateView(screenId, state) {
    const label = window.VELORA_DATA.meta[screenId]?.title || 'Workspace';
    if (state === 'loading') {
      return `
        <div style="padding:36px;display:grid;place-items:center;height:100%;">
          <div class="state-panel" style="max-width:460px;width:100%;border-style:solid;">
            <div class="state-icon accent"><span class="spinner" style="width:22px;height:22px;"></span></div>
            <h2 class="state-title">Loading ${label}…</h2>
            <p class="state-desc">Initializing local metadata and verifying workspace storage paths. Heavy AI model weights load on demand.</p>
            <div class="progress is-indeterminate" style="max-width:260px;"><div class="progress-fill"></div></div>
          </div>
        </div>`;
    }
    if (state === 'empty') {
      const empties = {
        generate: ['No generation history yet', 'Write a script line in the editor and press Generate Speech to create your first local audio clip.', 'Start Generating'],
        voice_lab: ['Your voice library is empty', 'Import a clean 10–30 second reference recording or capture directly with your microphone to create a zero-shot voice.', 'Import Reference Audio'],
        dialogue_studio: ['No scenes in this project', 'Create your first scene and assign voices to characters to start writing multi-speaker dialogue.', 'New Scene'],
        dubbing_studio: ['No video loaded', 'Drop an MP4, MOV, or MKV file to transcribe speakers, adapt dialogue, and synchronize localized dubbing.', 'Import Video'],
        developer_hub: ['No API requests yet', 'Start the local REST/MCP server to accept requests from your scripts, apps, or coding agents.', 'Start Local Server'],
      };
      const [t, d, cta] = empties[screenId] || [`No ${label.toLowerCase()} items yet`, 'Import media or create a new item to populate this workspace.', 'Get Started'];
      return `
        <div style="padding:36px;display:grid;place-items:center;height:100%;">
          <div class="state-panel" style="max-width:480px;width:100%;">
            <div class="state-icon"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round"><path d="M4 12v-1M8 16V8M12 19V5M16 15V9M20 12.5v-1"/></svg></div>
            <h2 class="state-title">${t}</h2>
            <p class="state-desc">${d}</p>
            <button type="button" class="btn btn-primary btn-sm" data-reset-state>${cta}</button>
          </div>
        </div>`;
    }
    if (state === 'error') {
      return `
        <div style="padding:36px;display:grid;place-items:center;height:100%;">
          <div class="state-panel" style="max-width:500px;width:100%;border-color:rgba(242,109,120,0.34);">
            <div class="state-icon error"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round"><circle cx="12" cy="12" r="9"/><path d="M12 8v5m0 3.5h.01"/></svg></div>
            <h2 class="state-title">${label} could not complete operation</h2>
            <p class="state-desc">GPU memory allocation was interrupted while preparing Velora-Pro 1.7B (FP16). Switch to INT8 quantized mode or free VRAM and retry. No local files were modified.</p>
            <div style="display:flex;gap:8px;flex-wrap:wrap;justify-content:center;">
              <button type="button" class="btn btn-secondary btn-sm" data-toast="Switched to Velora-Pro 1.7B (INT8)" data-reset-state>Switch to INT8</button>
              <button type="button" class="btn btn-primary btn-sm" data-reset-state>Retry Operation</button>
            </div>
          </div>
        </div>`;
    }
    return '';
  },

  generate(appState) {
    const warn = appState.viewState === 'warning'
      ? `<div class="banner banner-warning"><span>&#9888;</span><span><strong>VRAM threshold reached (10.6 / 12.0 GB).</strong> Close background GPU apps or enable INT8 quantization in Settings before long-form batch jobs.</span></div>`
      : '';
    const histHtml = window.VELORA_DATA.history.map((h, idx) => `
      <button type="button" class="history-pill ${idx === appState.activeHistory ? 'is-active' : ''}" data-history="${idx}">
        <span class="history-pill-text">${h.text}</span>
        <span class="history-pill-meta"><span>${h.voice}</span><span class="mono">${h.dur} · ${h.time}</span></span>
      </button>`).join('');

    return `
      <div class="gen-layout">
        <div class="gen-main">
          ${warn}
          <section class="editor-surface" aria-label="Speech script editor">
            <div class="editor-toolbar">
              <div class="tag-row">
                <span class="overline" style="margin-right:4px;">Insert cue</span>
                <button type="button" class="inline-chip" data-insert="[pause 0.4s]">[pause 0.4s]</button>
                <button type="button" class="inline-chip" data-insert="[calm]">[calm]</button>
                <button type="button" class="inline-chip" data-insert="[emphasis]">[emphasis]</button>
                <button type="button" class="inline-chip" data-insert="[breath]">[breath]</button>
              </div>
              <div style="display:flex;align-items:center;gap:6px;">
                <span class="badge badge-neutral mono" id="genCharCount">214 chars · ~11s</span>
                <button type="button" class="btn btn-ghost btn-sm" id="clearScriptBtn">Clear</button>
              </div>
            </div>
            <textarea class="script-area scroll-y" id="genScript" aria-label="Text to synthesize" placeholder="Type or paste your script here…">${appState.script}</textarea>
            <div class="editor-footer">
              <div style="display:flex;align-items:center;gap:10px;">
                <span style="font-size:12px;color:var(--text-muted);" id="genStatusText"><span class="status-dot ok" style="margin-right:6px;"></span>Local model ready · CUDA BF16</span>
                <div class="progress" id="genProgressWrap" style="width:140px;display:none;"><div class="progress-fill" id="genProgressFill" style="width:0%;"></div></div>
              </div>
              <div style="display:flex;align-items:center;gap:8px;">
                <span class="kbd" title="Shortcut">Ctrl+Enter</span>
                <button type="button" class="btn btn-primary" id="generateBtn">
                  <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M4 12v-1M8 16V8M12 19V5M16 15V9M20 12.5v-1"/></svg>
                  Generate Speech
                </button>
              </div>
            </div>
          </section>

          <section class="output-dock" aria-label="Generated audio preview">
            <div class="output-top">
              <div style="display:flex;align-items:center;gap:10px;">
                <strong style="font-size:13px;" id="genTakeTitle">Take #04 · Elena — Documentary</strong>
                <span class="badge badge-success">&#10003; Mastered</span>
                <span class="mono" style="font-size:11.5px;color:var(--text-muted);">48 kHz · 24-bit WAV · −16.0 LUFS</span>
              </div>
              <div style="display:flex;gap:6px;">
                <button type="button" class="btn btn-secondary btn-sm" id="regenBtn">Regenerate</button>
                <button type="button" class="btn btn-secondary btn-sm" data-open-export="observatory_take04">Export…</button>
              </div>
            </div>
            <div class="player-strip">
              <button type="button" class="play-btn" data-wave-play="genWave" aria-label="Play generated speech">
                <svg viewBox="0 0 24 24" fill="currentColor"><path d="M8 5.5v13l11-6.5Z"/></svg>
              </button>
              <div class="wave-wrap" data-wave-scrub="genWave"><canvas id="genWave" data-seed="42"></canvas></div>
              <span class="mono" id="genWaveTime" style="font-size:12px;color:var(--text-secondary);min-width:86px;text-align:right;">00:00 / 00:11</span>
            </div>
            <div class="history-strip" aria-label="Recent generations">${histHtml}</div>
          </section>
        </div>

        <aside class="inspector" aria-label="Voice and generation controls">
          <div class="inspector-section">
            <div class="overline">Voice &amp; Language</div>
            <label class="field">
              <span class="field-label">Voice Profile</span>
              <select class="select" id="genVoiceSel">
                ${window.VELORA_DATA.voices.map(v => `<option value="${v.id}" ${v.id === appState.genVoice ? 'selected' : ''}>${v.name}</option>`).join('')}
              </select>
            </label>
            <div style="display:grid;grid-template-columns:1fr 1fr;gap:8px;">
              <label class="field">
                <span class="field-label">Language</span>
                <select class="select"><option>Auto-detect</option><option selected>English (US)</option><option>English (UK)</option><option>Japanese</option><option>Spanish</option></select>
              </label>
              <label class="field">
                <span class="field-label">Engine</span>
                <select class="select"><option>Velora-Pro 1.7B</option><option>Velora-Fast 0.6B</option><option>Velora-INT8</option></select>
              </label>
            </div>
          </div>
          <hr class="divider">
          <div class="inspector-section">
            <div class="overline">Delivery &amp; Expression</div>
            <label class="field">
              <span class="field-label">Tone Preset</span>
              <select class="select"><option>Documentary Calm</option><option>Warm Narrative</option><option>Broadcast Crisp</option><option>Intimate Whisper</option></select>
            </label>
            <label class="field">
              <span class="field-label">Stability <span class="mono" data-val-for="sStab" style="color:var(--cyan-text);">68%</span></span>
              <input class="slider" id="sStab" type="range" min="0" max="100" value="68" data-fmt="pct">
            </label>
            <label class="field">
              <span class="field-label">Expressiveness <span class="mono" data-val-for="sExpr" style="color:var(--cyan-text);">54%</span></span>
              <input class="slider" id="sExpr" type="range" min="0" max="100" value="54" data-fmt="pct">
            </label>
            <label class="field">
              <span class="field-label">Speaking Pace <span class="mono" data-val-for="sPace" style="color:var(--cyan-text);">1.00×</span></span>
              <input class="slider" id="sPace" type="range" min="70" max="140" value="100" data-fmt="speed">
            </label>
          </div>
          <hr class="divider">
          <div class="inspector-section">
            <div class="overline">Output &amp; Determinism</div>
            <label class="field">
              <span class="field-label">Seed <span style="font-size:10.5px;color:var(--text-muted);">(blank = random)</span></span>
              <input class="input mono" type="text" value="849204" aria-label="Generation seed">
            </label>
            <label class="switch-row">
              <span class="switch-text"><span class="switch-title">Auto-master (−16 LUFS)</span><span class="switch-desc">Apply peak-safe normalization</span></span>
              <input class="switch" type="checkbox" role="switch" switch checked>
            </label>
            <label class="switch-row">
              <span class="switch-text"><span class="switch-title">Trim edge silence</span><span class="switch-desc">Remove lead/tail room noise</span></span>
              <input class="switch" type="checkbox" role="switch" switch checked>
            </label>
          </div>
        </aside>
      </div>`;
  },

  voice_lab(appState) {
    const sel = window.VELORA_DATA.voices.find(v => v.id === appState.activeVoice) || window.VELORA_DATA.voices[0];
    const filtered = window.VELORA_DATA.voices.filter(v => appState.voiceFilter === 'All' || v.type === appState.voiceFilter);
    const warn = appState.viewState === 'warning'
      ? `<div class="banner banner-warning"><span>&#9888;</span><span><strong>Reference clip warning:</strong> <code>mika_field_take.wav</code> is 7.2 s with SNR 28.3 dB. For reliable cloning, provide 15–30 s of clean speech.</span></div>`
      : '';
    return `
      <div class="voice-layout">
        <aside class="voice-list-pane" aria-label="Voice library">
          <div class="search-box">
            <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round"><circle cx="11" cy="11" r="7"/><path d="m20 20-3.5-3.5"/></svg>
            <input class="input" type="search" placeholder="Search voice library…">
          </div>
          <div class="tabs" style="width:100%;justify-content:space-between;">
            ${['All', 'Reference', 'Cloned', 'Trained'].map(f => `<button type="button" class="tab ${appState.voiceFilter === f ? 'is-active' : ''}" style="flex:1;justify-content:center;" data-voice-filter="${f}">${f}</button>`).join('')}
          </div>
          <div class="voice-cards scroll-y">
            ${filtered.map(v => `
              <button type="button" class="voice-card ${v.id === sel.id ? 'is-active' : ''}" data-select-voice="${v.id}">
                <div class="voice-avatar" style="background:linear-gradient(135deg, ${v.color}, #1e2330);">${v.initials}</div>
                <div style="min-width:0;flex:1;">
                  <div style="display:flex;align-items:center;justify-content:space-between;gap:6px;">
                    <strong style="font-size:12.5px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">${v.name}</strong>
                  </div>
                  <div style="display:flex;align-items:center;gap:6px;margin-top:4px;">
                    <span class="badge ${v.badge}" style="height:19px;font-size:10px;">${v.type}</span>
                    <span class="mono" style="font-size:10.5px;color:var(--text-muted);">${v.lang} · ${v.dur}</span>
                  </div>
                </div>
              </button>`).join('')}
          </div>
          <button type="button" class="btn btn-primary" style="width:100%;" data-toast="Ready to create a new voice profile">+ New Voice Profile</button>
        </aside>

        <section class="voice-detail-pane scroll-y">
          ${warn}
          <div style="display:flex;align-items:flex-start;justify-content:space-between;gap:14px;flex-wrap:wrap;">
            <div style="display:flex;align-items:center;gap:14px;">
              <div class="voice-avatar" style="width:52px;height:52px;font-size:16px;background:linear-gradient(135deg, ${sel.color}, #1e2330);">${sel.initials}</div>
              <div>
                <h2 style="margin:0 0 4px;font-size:20px;font-weight:600;">${sel.name}</h2>
                <div style="display:flex;gap:8px;align-items:center;flex-wrap:wrap;">
                  <span class="badge ${sel.badge}">${sel.type} Voice</span>
                  <span class="badge ${sel.verified ? 'badge-success' : 'badge-warning'}">${sel.verified ? '&#10003; Validation Passed' : '&#9888; Review Reference'}</span>
                  <span style="font-size:12px;color:var(--text-muted);">${sel.lang}</span>
                </div>
              </div>
            </div>
            <div style="display:flex;gap:8px;">
              <button type="button" class="btn btn-secondary btn-sm" data-toast="Preview synthesized with ${sel.name}">Preview Voice</button>
              <button type="button" class="btn btn-primary btn-sm" data-use-voice="${sel.id}">Use in Generate</button>
            </div>
          </div>

          <p style="margin:0;color:var(--text-secondary);font-size:13px;">${sel.notes}</p>

          <div class="card card-pad" style="display:flex;flex-direction:column;gap:12px;">
            <div style="display:flex;justify-content:space-between;align-items:center;">
              <strong>Reference Audio Preview</strong>
              <span class="mono" style="font-size:11.5px;color:var(--text-muted);">reference_clean.wav · ${sel.dur}</span>
            </div>
            <div class="player-strip">
              <button type="button" class="play-btn" data-wave-play="voiceWave" aria-label="Play reference audio">
                <svg viewBox="0 0 24 24" fill="currentColor"><path d="M8 5.5v13l11-6.5Z"/></svg>
              </button>
              <div class="wave-wrap" data-wave-scrub="voiceWave"><canvas id="voiceWave" data-seed="17"></canvas></div>
              <span class="mono" id="voiceWaveTime" style="font-size:11.5px;color:var(--text-secondary);min-width:86px;text-align:right;">00:00 / ${sel.dur.slice(0,5)}</span>
            </div>
            <div class="metric-grid">
              <div class="metric-tile"><div class="metric-k">Signal-to-Noise</div><div class="metric-v" style="color:${sel.verified ? 'var(--success)' : 'var(--warning)'};">${sel.snr}</div></div>
              <div class="metric-tile"><div class="metric-k">Sample Rate</div><div class="metric-v">${sel.rate}</div></div>
              <div class="metric-tile"><div class="metric-k">Loudness</div><div class="metric-v">${sel.lufs} LUFS</div></div>
              <div class="metric-tile"><div class="metric-k">Clipping</div><div class="metric-v">0.00%</div></div>
            </div>
          </div>

          <div class="dropzone">
            <div style="display:flex;flex-direction:column;gap:3px;">
              <strong style="font-size:13.5px;">Zero-Shot Cloning &amp; Capture</strong>
              <span style="font-size:12.5px;color:var(--text-secondary);">Drop WAV, FLAC, or MP3 (10–60 s clean speech) or record directly from your studio microphone.</span>
            </div>
            <div style="display:flex;gap:8px;">
              <button type="button" class="btn btn-secondary btn-sm" id="recordRefBtn">Record Audio</button>
              <button type="button" class="btn btn-primary btn-sm" data-toast="File import dialog opened (prototype)">Import File…</button>
            </div>
          </div>

          <div class="card card-pad" style="display:flex;flex-direction:column;gap:12px;">
            <div style="display:flex;justify-content:space-between;align-items:center;">
              <strong>Optional Fine-Tuning</strong>
              <span class="badge badge-neutral">LoRA · Local GPU</span>
            </div>
            <p style="margin:0;font-size:12.5px;color:var(--text-secondary);">For long-form projects with 5–15 minutes of clean studio audio, train a dedicated adapter stored privately in your local model folder.</p>
            <div style="display:flex;align-items:center;justify-content:space-between;gap:12px;flex-wrap:wrap;">
              <span class="mono" style="font-size:11.5px;color:var(--text-muted);">Est. VRAM: 7.4 GB · ~14 min on RTX 4070</span>
              <button type="button" class="btn btn-secondary btn-sm" data-toast="Fine-tuning job queued in prototype preview">Configure Training…</button>
            </div>
          </div>
        </section>
      </div>`;
  },

  expression_lab(appState) {
    const isFast = appState.exprModel === 'fast';
    const warn = appState.viewState === 'warning' || isFast
      ? `<div class="banner banner-info"><span>&#9432;</span><span><strong>Model capability notice:</strong> <em>Velora-Fast 0.6B</em> does not support free-form style prompts or emphasis spans. Switch to <strong>Velora-Pro 1.7B</strong> for full expressive control.</span></div>`
      : '';
    return `
      <div class="expr-layout">
        <div class="expr-main scroll-y">
          ${warn}
          <div style="display:flex;align-items:center;justify-content:space-between;gap:12px;flex-wrap:wrap;">
            <div>
              <h2 style="margin:0;font-size:15px;font-weight:600;">Emotion Presets</h2>
              <span style="font-size:12px;color:var(--text-muted);">Select an expressive target to shape prosody, pitch contour, and breath cadence.</span>
            </div>
            <div style="display:flex;align-items:center;gap:8px;">
              <label for="exprModelSel" style="font-size:12px;color:var(--text-muted);">Model</label>
              <select class="select" id="exprModelSel" style="width:170px;">
                <option value="pro" ${!isFast ? 'selected' : ''}>Velora-Pro 1.7B</option>
                <option value="fast" ${isFast ? 'selected' : ''}>Velora-Fast 0.6B</option>
              </select>
            </div>
          </div>

          <div class="emotion-grid">
            ${window.VELORA_DATA.emotions.map(em => `
              <button type="button" class="emotion-tile ${appState.activeEmotion === em.id ? 'is-active' : ''}" data-emotion="${em.id}">
                <div style="display:flex;justify-content:space-between;align-items:center;">
                  <span class="emotion-name">${em.name}</span>
                  ${appState.activeEmotion === em.id ? '<span class="status-dot live"></span>' : ''}
                </div>
                <span class="emotion-desc">${em.desc}</span>
              </button>`).join('')}
          </div>

          <section class="card card-pad" style="display:flex;flex-direction:column;gap:10px;">
            <div style="display:flex;justify-content:space-between;align-items:center;">
              <strong style="font-size:13.5px;">Delivery Instruction / Prompt</strong>
              <span class="badge ${isFast ? 'badge-warning' : 'badge-success'}">${isFast ? '&#9888; Not supported on Fast' : '&#10003; Supported by Pro 1.7B'}</span>
            </div>
            <textarea class="textarea" rows="3" ${isFast ? 'disabled' : ''} placeholder="Describe pacing, breathiness, and intent…">Deliver with measured awe — subtle pause before the final phrase, lowering vocal pitch gently on "unmistakably clear."</textarea>
          </section>

          <section style="display:flex;flex-direction:column;gap:10px;">
            <div style="display:flex;justify-content:space-between;align-items:center;">
              <strong style="font-size:14px;">A / B Take Comparison</strong>
              <button type="button" class="btn btn-primary btn-sm" data-toast="Generated fresh Take B using ${appState.activeEmotion} preset">Generate Comparison</button>
            </div>
            <div class="ab-grid">
              <div class="ab-card">
                <div style="display:flex;justify-content:space-between;align-items:center;">
                  <strong>Take A · Neutral Baseline</strong>
                  <span class="badge badge-neutral">00:08.4</span>
                </div>
                <div class="player-strip" style="padding:7px 10px;">
                  <button type="button" class="play-btn" style="width:32px;height:32px;" data-wave-play="abWaveA" aria-label="Play Take A">
                    <svg viewBox="0 0 24 24" fill="currentColor" style="width:14px;height:14px;"><path d="M8 5.5v13l11-6.5Z"/></svg>
                  </button>
                  <div class="wave-wrap" style="height:36px;" data-wave-scrub="abWaveA"><canvas id="abWaveA" data-seed="5"></canvas></div>
                </div>
                <button type="button" class="btn btn-secondary btn-sm" data-toast="Promoted Take A to active draft">Keep Take A</button>
              </div>
              <div class="ab-card is-winner">
                <div style="display:flex;justify-content:space-between;align-items:center;">
                  <strong>Take B · ${appState.activeEmotion.charAt(0).toUpperCase() + appState.activeEmotion.slice(1)} (72%)</strong>
                  <span class="badge badge-cyan">&#10003; Active</span>
                </div>
                <div class="player-strip" style="padding:7px 10px;">
                  <button type="button" class="play-btn" style="width:32px;height:32px;" data-wave-play="abWaveB" aria-label="Play Take B">
                    <svg viewBox="0 0 24 24" fill="currentColor" style="width:14px;height:14px;"><path d="M8 5.5v13l11-6.5Z"/></svg>
                  </button>
                  <div class="wave-wrap" style="height:36px;" data-wave-scrub="abWaveB"><canvas id="abWaveB" data-seed="29"></canvas></div>
                </div>
                <button type="button" class="btn btn-primary btn-sm" data-toast="Promoted Take B as default expression preset">Keep Take B</button>
              </div>
            </div>
          </section>
        </div>

        <aside class="inspector" aria-label="Prosody parameters">
          <div class="inspector-section">
            <div class="overline">Prosody Controls</div>
            <label class="field">
              <span class="field-label">Emotion Intensity <span class="mono" data-val-for="eInt" style="color:var(--cyan-text);">72%</span></span>
              <input class="slider" id="eInt" type="range" min="0" max="100" value="72" data-fmt="pct">
            </label>
            <label class="field">
              <span class="field-label">Speaking Pace <span class="mono" data-val-for="ePace" style="color:var(--cyan-text);">0.94×</span></span>
              <input class="slider" id="ePace" type="range" min="65" max="140" value="94" data-fmt="speed">
            </label>
            <label class="field">
              <span class="field-label">Pause Length <span class="mono" data-val-for="ePause" style="color:var(--cyan-text);">420 ms</span></span>
              <input class="slider" id="ePause" type="range" min="100" max="1200" value="420" data-fmt="ms">
            </label>
            <label class="field">
              <span class="field-label">Emphasis Weight <span class="mono" data-val-for="eEmph" style="color:var(--cyan-text);">${isFast ? 'Locked' : '64%'}</span></span>
              <input class="slider" id="eEmph" type="range" min="0" max="100" value="64" data-fmt="pct" ${isFast ? 'disabled' : ''}>
            </label>
          </div>
          <hr class="divider">
          <div class="inspector-section">
            <div class="overline">Delivery Style</div>
            <select class="select"><option>Cinematic Narration</option><option>Conversational Studio</option><option>Crisp Technical</option><option>Hushed Close-Mic</option></select>
            <button type="button" class="btn btn-secondary" data-toast="Saved custom expression preset">Save Preset…</button>
          </div>
        </aside>
      </div>`;
  },

  dialogue_studio(appState) {
    const activeLine = window.VELORA_DATA.dialogueLines[appState.activeLine] || window.VELORA_DATA.dialogueLines[0];
    return `
      <div class="dlg-layout">
        <aside class="dlg-rail" aria-label="Scenes and characters">
          <div>
            <div class="overline" style="padding:0 6px 6px;">Project</div>
            <select class="select" style="font-weight:500;">
              <option>Echoes of Atacama</option>
              <option>Orbital Drift — Ep. 03</option>
            </select>
          </div>
          <div>
            <div class="overline" style="padding:0 6px 6px;">Scenes</div>
            <button type="button" class="scene-item"><span>01 · Cold Open</span><span class="mono" style="font-size:10.5px;">0:42</span></button>
            <button type="button" class="scene-item is-active"><span>02 · Observatory</span><span class="mono" style="font-size:10.5px;">0:22</span></button>
            <button type="button" class="scene-item"><span>03 · Signal Lock</span><span class="mono" style="font-size:10.5px;">1:15</span></button>
          </div>
          <div>
            <div class="overline" style="padding:0 6px 6px;">Cast &amp; Voice Map</div>
            <div class="char-item"><span class="spk-pill"><span class="spk-dot" style="background:var(--spk-1);"></span>Elena</span><span style="font-size:11px;color:var(--text-muted);">Doc</span></div>
            <div class="char-item"><span class="spk-pill"><span class="spk-dot" style="background:var(--spk-2);"></span>Marcus</span><span style="font-size:11px;color:var(--text-muted);">Host</span></div>
            <div class="char-item"><span class="spk-pill"><span class="spk-dot" style="background:var(--spk-3);"></span>Narrator</span><span style="font-size:11px;color:var(--text-muted);">Clara</span></div>
          </div>
        </aside>

        <section class="dlg-center">
          <div class="dlg-lines scroll-y">
            ${appState.viewState === 'warning' ? `<div class="banner banner-warning"><span>&#9888;</span><span>Line 03 uses a whisper tag not supported on the fallback model. Keep Velora-Pro 1.7B loaded for batch rendering.</span></div>` : ''}
            ${window.VELORA_DATA.dialogueLines.map((line, i) => `
              <div class="dlg-line ${i === appState.activeLine ? 'is-active' : ''}" data-select-line="${i}">
                <div style="display:flex;flex-direction:column;gap:5px;">
                  <span class="spk-pill"><span class="spk-dot" style="background:${line.color};"></span>${line.char}</span>
                  <span class="badge badge-neutral" style="width:fit-content;height:19px;font-size:10px;">${line.emotion}</span>
                </div>
                <textarea class="dlg-textarea" rows="2" aria-label="${line.char} line ${i+1}">${line.text}</textarea>
                <div style="display:flex;flex-direction:column;align-items:flex-end;gap:6px;">
                  <span class="mono" style="font-size:11px;color:var(--text-muted);">${line.dur}</span>
                  <div style="display:flex;gap:4px;">
                    <button type="button" class="btn btn-icon btn-sm" title="Play line" aria-label="Play line ${i+1}" data-toast="Playing line ${i+1} (${line.char})">
                      <svg viewBox="0 0 24 24" fill="currentColor" style="width:12px;height:12px;"><path d="M8 5.5v13l11-6.5Z"/></svg>
                    </button>
                    <button type="button" class="btn btn-icon btn-sm" title="Regenerate line" aria-label="Regenerate line ${i+1}" data-toast="Regenerated line ${i+1}">
                      <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" style="width:12px;height:12px;"><path d="M3 12a9 9 0 1 0 3-6.7L3 8"/><path d="M3 3v5h5"/></svg>
                    </button>
                  </div>
                </div>
              </div>`).join('')}
            <button type="button" class="btn btn-secondary btn-sm" style="align-self:flex-start;" id="addDialogueLineBtn">+ Add Dialogue Line</button>
          </div>
          <div class="dlg-bottom">
            <span class="mono" style="font-size:11.5px;color:var(--text-secondary);">4 lines · Total 00:22.4 · Gap 350 ms</span>
            <div style="display:flex;gap:8px;">
              <button type="button" class="btn btn-secondary btn-sm" data-toast="Playing full stitched scene">Play Scene</button>
              <button type="button" class="btn btn-secondary btn-sm" data-open-export="scene02_observatory">Export Stems…</button>
              <button type="button" class="btn btn-primary btn-sm" data-toast="Batch generating 4 dialogue lines…">Batch Generate</button>
            </div>
          </div>
        </section>

        <aside class="inspector" aria-label="Selected line inspector">
          <div class="inspector-section">
            <div class="overline">Line Inspector · #0${appState.activeLine + 1}</div>
            <label class="field">
              <span class="field-label">Character Voice</span>
              <select class="select"><option>${activeLine.voice}</option><option>Elena — Documentary</option><option>Marcus — Deep Host</option><option>Clara — Studio Warm</option></select>
            </label>
            <label class="field">
              <span class="field-label">Emotion</span>
              <select class="select"><option>${activeLine.emotion}</option><option>Neutral</option><option>Calm</option><option>Dramatic</option><option>Whispering</option></select>
            </label>
            <label class="field">
              <span class="field-label">Lead Pause <span class="mono" data-val-for="dGap" style="color:var(--cyan-text);">350 ms</span></span>
              <input class="slider" id="dGap" type="range" min="0" max="1500" value="350" data-fmt="ms">
            </label>
          </div>
          <hr class="divider">
          <div class="inspector-section">
            <div class="overline">Line Take Preview</div>
            <div class="player-strip" style="padding:8px;">
              <button type="button" class="play-btn" style="width:30px;height:30px;" data-wave-play="dlgWave" aria-label="Play selected line">
                <svg viewBox="0 0 24 24" fill="currentColor" style="width:12px;height:12px;"><path d="M8 5.5v13l11-6.5Z"/></svg>
              </button>
              <div class="wave-wrap" style="height:34px;" data-wave-scrub="dlgWave"><canvas id="dlgWave" data-seed="88"></canvas></div>
            </div>
          </div>
        </aside>
      </div>`;
  },

  dubbing_studio(appState) {
    const seg = window.VELORA_DATA.dubSegments[appState.activeDub] || window.VELORA_DATA.dubSegments[0];
    return `
      <div class="dub-layout">
        <div class="dub-top">
          <div class="video-stage">
            <div class="video-frame">
              <img src="../../assets/illustrations/dubbing-video-frame.png" alt="Dubbing video preview frame showing documentary presenter">
              <div class="subtitle-overlay" id="dubSubOverlay">${seg.tr}</div>
            </div>
            <div class="dub-transport">
              <div style="display:flex;align-items:center;gap:8px;">
                <button type="button" class="btn btn-primary btn-sm" id="dubPlayBtn">&#9654; Play</button>
                <span class="mono" id="dubTimecode" style="font-size:12px;color:var(--text-secondary);">00:08.12 / 00:42.00</span>
              </div>
              <div style="display:flex;align-items:center;gap:6px;">
                <span class="badge badge-cyan">ES-ES Dub</span>
                <button type="button" class="btn btn-secondary btn-sm" data-open-export="midnight_signal_es">Export MP4…</button>
              </div>
            </div>
          </div>

          <aside class="dub-inspector scroll-y" aria-label="Segment inspector">
            ${appState.viewState === 'warning' ? `<div class="banner banner-warning"><span>&#9888;</span><span>Segment 2 exceeds source duration by +0.42 s. Adjust pace or trim phrasing.</span></div>` : ''}
            <div style="display:flex;align-items:center;justify-content:space-between;">
              <div class="overline">Segment Inspector</div>
              <span class="badge ${seg.ok ? 'badge-success' : 'badge-warning'}">${seg.ok ? '&#10003;' : '&#9888;'} ${seg.sync}</span>
            </div>
            <label class="field">
              <span class="field-label">Mapped Speaker</span>
              <select class="select"><option>${seg.spk}</option><option>Speaker 1 · Elena</option><option>Speaker 2 · Marcus</option></select>
            </label>
            <label class="field">
              <span class="field-label">Source Transcript (EN)</span>
              <textarea class="textarea" rows="2">${seg.src}</textarea>
            </label>
            <label class="field">
              <span class="field-label">Adapted Dubbing Line (ES)</span>
              <textarea class="textarea" rows="2" id="dubAdaptText">${seg.tr}</textarea>
            </label>
            <div style="display:grid;grid-template-columns:1fr 1fr;gap:8px;">
              <button type="button" class="btn btn-secondary btn-sm" data-toast="Auto-fitted speaking rate to match lip timing">Auto-Fit Sync</button>
              <button type="button" class="btn btn-primary btn-sm" data-toast="Re-synthesized dubbed segment">Regenerate Clip</button>
            </div>
            <hr class="divider">
            <label class="field">
              <span class="field-label">Background Music Stem <span class="mono" data-val-for="dubBgVol" style="color:var(--cyan-text);">−12 dB</span></span>
              <input class="slider" id="dubBgVol" type="range" min="-36" max="0" value="-12" data-fmt="db">
            </label>
          </aside>
        </div>

        <section class="timeline-panel" aria-label="Multi-track dubbing timeline">
          <div class="timeline-toolbar">
            <div style="display:flex;align-items:center;gap:8px;">
              <span class="overline">Timeline Tracks</span>
              <span class="mono" style="font-size:11px;color:var(--text-muted);">Click ruler to scrub · Click clip to edit</span>
            </div>
            <div style="display:flex;gap:6px;">
              <button type="button" class="btn btn-ghost btn-sm" data-toast="Re-ran speaker diarization">Detect Speakers</button>
              <button type="button" class="btn btn-secondary btn-sm" data-toast="Imported SRT captions">Import SRT</button>
            </div>
          </div>
          <div class="timeline-body">
            <div class="track-headers">
              <div class="track-hdr ruler-spacer">TIME</div>
              <div class="track-hdr">Video / Picture</div>
              <div class="track-hdr">Original Audio</div>
              <div class="track-hdr"><span style="color:var(--accent-text);">Elena · ES</span><span class="badge badge-accent" style="height:17px;font-size:9px;padding:0 5px;">S1</span></div>
              <div class="track-hdr"><span style="color:var(--cyan-text);">Marcus · ES</span><span class="badge badge-cyan" style="height:17px;font-size:9px;padding:0 5px;">S2</span></div>
              <div class="track-hdr">Ambience &amp; Music</div>
              <div class="track-hdr">Subtitles</div>
            </div>
            <div class="timeline-lanes" id="timelineLanes">
              <div class="ruler" id="timelineRuler">
                <div class="ruler-tick">00:00</div><div class="ruler-tick">00:07</div><div class="ruler-tick">00:14</div><div class="ruler-tick">00:21</div><div class="ruler-tick">00:28</div><div class="ruler-tick">00:35</div>
              </div>
              <div class="lane"><div class="clip vid" style="left:0%;width:99%;">Midnight_Signal_Trailer.mp4 · 24 fps · 1080p</div></div>
              <div class="lane"><div class="clip orig" style="left:2%;width:94%;">source_interview_48k.wav (isolated dialogue stem)</div></div>
              <div class="lane">
                <div class="clip s1 ${appState.activeDub === 0 ? 'is-selected' : ''}" style="left:4%;width:22%;" data-dub-clip="0">Cuando construimos…</div>
                <div class="clip s1 ${appState.activeDub === 2 ? 'is-selected' : ''}" style="left:53%;width:24%;" data-dub-clip="2">Y una vez que escuchas…</div>
                <div class="clip s1 ${appState.activeDub === 3 ? 'is-selected' : ''}" style="left:81%;width:15%;" data-dub-clip="3">Toma cuatro</div>
              </div>
              <div class="lane">
                <div class="clip s2 ${appState.activeDub === 1 ? 'is-selected' : ''}" style="left:30%;width:18%;" data-dub-clip="1">&#9888; +0.42s · Sin embargo…</div>
              </div>
              <div class="lane"><div class="clip bg" style="left:0%;width:99%;">Atacama_Score_Bed.wav (ducked −12 dB)</div></div>
              <div class="lane">
                <div class="clip sub" style="left:4%;width:22%;">Subtitle 01</div>
                <div class="clip sub" style="left:30%;width:18%;">Subtitle 02</div>
                <div class="clip sub" style="left:53%;width:24%;">Subtitle 03</div>
                <div class="clip sub" style="left:81%;width:15%;">Subtitle 04</div>
              </div>
              <div class="playhead" id="dubPlayhead" style="left:${appState.dubPos}%;"></div>
            </div>
          </div>
        </section>
      </div>`;
  },

  audio_workshop(appState) {
    return `
      <div class="work-layout">
        <section class="work-main scroll-y">
          ${appState.viewState === 'warning' ? `<div class="banner banner-warning"><span>&#9888;</span><span>Input clip peaks at −0.1 dBFS. Enable true-peak limiting (−1.0 dBTP) before exporting MP3.</span></div>` : ''}
          <div style="display:flex;align-items:center;justify-content:space-between;flex-wrap:wrap;gap:10px;">
            <div>
              <h2 style="margin:0;font-size:15.5px;font-weight:600;">observatory_master_mix.wav</h2>
              <span class="mono" style="font-size:11.5px;color:var(--text-muted);">48 kHz · 24-bit Stereo · 00:48.60 · Peak −1.4 dB</span>
            </div>
            <div style="display:flex;gap:8px;">
              <button type="button" class="btn btn-secondary btn-sm" data-toast="Imported audio file into Workshop queue">Import Audio…</button>
              <button type="button" class="btn btn-primary btn-sm" data-open-export="observatory_processed">Export Processed…</button>
            </div>
          </div>

          <div class="trim-well">
            <div class="trim-region" id="trimRegion" style="left:8%;right:12%;"></div>
            <div class="wave-wrap" style="height:126px;" data-wave-scrub="workWave"><canvas id="workWave" data-seed="123"></canvas></div>
          </div>

          <div style="display:flex;align-items:center;justify-content:space-between;gap:12px;flex-wrap:wrap;">
            <div style="display:flex;align-items:center;gap:10px;">
              <button type="button" class="play-btn" style="width:36px;height:36px;" data-wave-play="workWave" aria-label="Play audio">
                <svg viewBox="0 0 24 24" fill="currentColor" style="width:15px;height:15px;"><path d="M8 5.5v13l11-6.5Z"/></svg>
              </button>
              <span class="mono" id="workWaveTime" style="font-size:12px;color:var(--text-secondary);">00:00 / 00:48</span>
            </div>
            <div style="display:flex;gap:6px;flex-wrap:wrap;">
              <span class="badge badge-accent">In: 00:03.9</span>
              <span class="badge badge-accent">Out: 00:42.8</span>
              <span class="badge badge-neutral">2 silence gaps detected</span>
            </div>
          </div>

          <div class="card" style="overflow:hidden;">
            <div style="padding:10px 14px;border-bottom:1px solid var(--border-subtle);display:flex;justify-content:space-between;align-items:center;">
              <strong style="font-size:13px;">Audio Stitching &amp; Batch Queue</strong>
              <button type="button" class="btn btn-ghost btn-sm" data-toast="Running batch queue…">Process All (3)</button>
            </div>
            <table class="data-table">
              <thead><tr><th>Clip</th><th>Duration</th><th>Processing</th><th>State</th></tr></thead>
              <tbody>
                <tr><td style="color:var(--text-primary);font-weight:500;">01_intro_elena.wav</td><td class="mono">00:11.4</td><td>Trim · −16 LUFS</td><td><span class="badge badge-success">&#10003; Done</span></td></tr>
                <tr><td style="color:var(--text-primary);font-weight:500;">02_narration_marcus.wav</td><td class="mono">00:18.2</td><td>Silence Cut · Norm</td><td><span class="badge badge-cyan">Queued</span></td></tr>
                <tr><td style="color:var(--text-primary);font-weight:500;">03_outro_clara.wav</td><td class="mono">00:19.0</td><td>Stitch · Fade Out</td><td><span class="badge badge-neutral">Pending</span></td></tr>
              </tbody>
            </table>
          </div>
        </section>

        <aside class="inspector" aria-label="Audio processing controls">
          <div class="inspector-section">
            <div class="overline">Trim &amp; Cleanup</div>
            <label class="switch-row">
              <span class="switch-text"><span class="switch-title">Silence Removal</span><span class="switch-desc">Strip gaps longer than threshold</span></span>
              <input class="switch" type="checkbox" role="switch" switch checked>
            </label>
            <label class="field">
              <span class="field-label">Threshold <span class="mono" data-val-for="wThresh" style="color:var(--cyan-text);">−44 dB</span></span>
              <input class="slider" id="wThresh" type="range" min="-64" max="-20" value="-44" data-fmt="db">
            </label>
          </div>
          <hr class="divider">
          <div class="inspector-section">
            <div class="overline">Loudness Normalization</div>
            <label class="switch-row">
              <span class="switch-text"><span class="switch-title">EBU R128 Normalize</span><span class="switch-desc">Consistent broadcast volume</span></span>
              <input class="switch" type="checkbox" role="switch" switch checked>
            </label>
            <label class="field">
              <span class="field-label">Target Loudness <span class="mono" data-val-for="wLufs" style="color:var(--cyan-text);">−16 LUFS</span></span>
              <input class="slider" id="wLufs" type="range" min="-24" max="-10" value="-16" data-fmt="lufs">
            </label>
          </div>
          <hr class="divider">
          <div class="inspector-section">
            <div class="overline">Export Preset</div>
            <select class="select"><option>Broadcast WAV (48 kHz / 24-bit)</option><option>Podcast MP3 (192 kbps)</option><option>Archive FLAC (Lossless)</option></select>
            <button type="button" class="btn btn-primary" data-toast="Applied processing chain (preview)">Apply Processing Chain</button>
          </div>
        </aside>
      </div>`;
  },

  developer_hub(appState) {
    const running = appState.apiRunning;
    return `
      <div class="dev-shell scroll-y">
        ${appState.viewState === 'warning' ? `<div class="banner banner-warning"><span>&#9888;</span><span>Rate-limit threshold reached on <code>POST /v1/audio/speech</code> (4 concurrent jobs). Adjust queue size in Settings.</span></div>` : ''}
        <section class="card card-pad" style="display:flex;align-items:center;justify-content:space-between;gap:14px;flex-wrap:wrap;">
          <div style="display:flex;align-items:center;gap:14px;flex-wrap:wrap;">
            <span class="badge ${running ? 'badge-success' : 'badge-neutral'}">${running ? '<span class="status-dot ok"></span> API Running' : '&#9632; Stopped'}</span>
            <span class="badge badge-cyan">&#9679; MCP Bridge Connected</span>
            <span class="mono" style="font-size:12.5px;color:var(--text-primary);">http://127.0.0.1:8742/v1</span>
          </div>
          <div style="display:flex;gap:8px;">
            <button type="button" class="btn btn-secondary btn-sm" data-copy="http://127.0.0.1:8742/v1">Copy Base URL</button>
            <button type="button" class="btn ${running ? 'btn-danger' : 'btn-primary'} btn-sm" id="toggleApiBtn">${running ? 'Stop Server' : 'Start Server'}</button>
          </div>
        </section>

        <div class="tabs-line" role="tablist">
          ${[['overview', 'Overview & SDK'], ['keys', 'API Keys'], ['logs', 'Request History'], ['mcp', 'MCP Integration']].map(([id, lbl]) => `
            <button type="button" class="tab-line ${appState.devTab === id ? 'is-active' : ''}" role="tab" aria-selected="${appState.devTab === id}" data-dev-tab="${id}">${lbl}</button>`).join('')}
        </div>

        ${appState.devTab === 'overview' ? `
          <div class="metric-grid" style="grid-template-columns:repeat(auto-fit,minmax(170px,1fr));">
            <div class="metric-tile"><div class="metric-k">Requests (24h)</div><div class="metric-v">1,284</div></div>
            <div class="metric-tile"><div class="metric-k">Avg. Synthesis Latency</div><div class="metric-v" style="color:var(--cyan-text);">318 ms</div></div>
            <div class="metric-tile"><div class="metric-k">Active Jobs / Queue</div><div class="metric-v">0 / 4 max</div></div>
            <div class="metric-tile"><div class="metric-k">Error Rate</div><div class="metric-v" style="color:var(--success);">0.08%</div></div>
          </div>
          <div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(320px,1fr));gap:14px;">
            <div class="card card-pad" style="display:flex;flex-direction:column;gap:10px;">
              <div style="display:flex;justify-content:space-between;align-items:center;"><strong>Python SDK Example</strong><button type="button" class="btn btn-ghost btn-sm" data-copy="from velora import Client">Copy</button></div>
              <pre class="code-block"><span class="code-kw">from</span> velora <span class="code-kw">import</span> Client

client = Client(<span class="code-str">"http://127.0.0.1:8742"</span>)
audio = client.speech.create(
    voice=<span class="code-str">"elena_doc"</span>,
    model=<span class="code-str">"velora-pro-1.7b"</span>,
    input=<span class="code-str">"Voice, reimagined locally."</span>,
    format=<span class="code-str">"wav"</span>,
)
audio.save(<span class="code-str">"output.wav"</span>)</pre>
            </div>
            <div class="card card-pad" style="display:flex;flex-direction:column;gap:10px;">
              <div style="display:flex;justify-content:space-between;align-items:center;"><strong>CLI Quickstart</strong><button type="button" class="btn btn-ghost btn-sm" data-copy="velora speak --voice elena_doc">Copy</button></div>
              <pre class="code-block"><span class="code-cmt"># Check local engine health</span>
velora status --json

<span class="code-cmt"># Synthesize directly to file</span>
velora speak --voice elena_doc \\
  --emotion calm --intensity <span class="code-num">0.7</span> \\
  --text <span class="code-str">"Signal lock confirmed."</span> \\
  --out ./signal.wav</pre>
            </div>
          </div>
          <div class="card" style="overflow:hidden;">
            <div style="padding:10px 16px;border-bottom:1px solid var(--border-subtle);display:flex;justify-content:space-between;align-items:center;">
              <strong style="font-size:13px;">Recent API Activity</strong>
              <button type="button" class="btn btn-ghost btn-sm" data-dev-tab="logs">View All Logs →</button>
            </div>
            <table class="data-table">
              <thead><tr><th>Request ID</th><th>Method</th><th>Endpoint</th><th>Status</th><th>Latency</th><th>Time</th></tr></thead>
              <tbody>
                ${window.VELORA_DATA.apiLogs.map(l => `
                  <tr>
                    <td class="mono">${l.id}</td>
                    <td><span class="badge badge-neutral mono">${l.method}</span></td>
                    <td class="mono" style="color:var(--text-primary);">${l.path}</td>
                    <td><span class="badge ${l.status < 300 ? 'badge-success' : 'badge-warning'} mono">${l.status}</span></td>
                    <td class="mono">${l.ms}</td>
                    <td class="mono">${l.time}</td>
                  </tr>`).join('')}
              </tbody>
            </table>
          </div>` : ''}

        ${appState.devTab === 'keys' ? `
          <div class="card" style="overflow:hidden;">
            <div style="padding:12px 16px;border-bottom:1px solid var(--border-subtle);display:flex;justify-content:space-between;align-items:center;">
              <div><strong>Local API Keys</strong><div style="font-size:11.5px;color:var(--text-muted);">Keys are hashed at rest and never written to logs or UI history.</div></div>
              <button type="button" class="btn btn-primary btn-sm" data-toast="Created new scoped API key (masked)">+ Generate Key</button>
            </div>
            <table class="data-table">
              <thead><tr><th>Name</th><th>Prefix</th><th>Scope</th><th>Last Used</th><th>Action</th></tr></thead>
              <tbody>
                <tr><td style="color:var(--text-primary);font-weight:500;">Local Automation</td><td class="mono">vlr_live_9f2a••••</td><td><span class="badge badge-accent">speech:write</span></td><td class="mono">2m ago</td><td><button type="button" class="btn btn-danger btn-sm" data-toast="Key revoked">Revoke</button></td></tr>
                <tr><td style="color:var(--text-primary);font-weight:500;">Agent MCP Bridge</td><td class="mono">vlr_mcp_4b1c••••</td><td><span class="badge badge-cyan">studio:all</span></td><td class="mono">Just now</td><td><button type="button" class="btn btn-danger btn-sm" data-toast="Key revoked">Revoke</button></td></tr>
              </tbody>
            </table>
          </div>` : ''}

        ${appState.devTab === 'logs' ? `
          <div class="card" style="overflow:hidden;">
            <table class="data-table">
              <thead><tr><th>Request ID</th><th>Method</th><th>Endpoint</th><th>Model</th><th>Status</th><th>Latency</th><th>Time</th></tr></thead>
              <tbody>
                ${window.VELORA_DATA.apiLogs.map(l => `
                  <tr>
                    <td class="mono">${l.id}</td>
                    <td><span class="badge badge-neutral mono">${l.method}</span></td>
                    <td class="mono" style="color:var(--text-primary);">${l.path}</td>
                    <td class="mono">${l.model}</td>
                    <td><span class="badge ${l.status < 300 ? 'badge-success' : 'badge-warning'} mono">${l.status}</span></td>
                    <td class="mono">${l.ms}</td>
                    <td class="mono">${l.time}</td>
                  </tr>`).join('')}
              </tbody>
            </table>
          </div>` : ''}

        ${appState.devTab === 'mcp' ? `
          <div class="card card-pad" style="display:flex;flex-direction:column;gap:12px;">
            <div style="display:flex;justify-content:space-between;align-items:center;">
              <div><strong>Model Context Protocol (MCP) Server</strong><div style="font-size:12px;color:var(--text-secondary);">Exposes <code>velora_speak</code>, <code>velora_list_voices</code>, and <code>velora_dub_status</code> over local stdio/SSE.</div></div>
              <span class="badge badge-success">&#10003; Connected</span>
            </div>
            <pre class="code-block">{
  <span class="code-str">"mcpServers"</span>: {
    <span class="code-str">"velora"</span>: { <span class="code-str">"command"</span>: <span class="code-str">"velora-mcp"</span>, <span class="code-str">"args"</span>: [<span class="code-str">"--local-only"</span>] }
  }
}</pre>
          </div>` : ''}
      </div>`;
  },

  settings(appState) {
    const cat = appState.settingsCat || 'general';
    const bodyMap = {
      appearance: `
        <h2 style="margin:0;font-size:18px;">Appearance &amp; Accessibility</h2>
        <div class="set-card">
          <div class="set-row">
            <div><strong style="font-size:13px;">Interface Theme</strong><div style="font-size:12px;color:var(--text-muted);">VELORA is calibrated for dark studio sessions</div></div>
            <select class="select" style="width:180px;"><option selected>Obsidian Dark</option><option>Deep Charcoal</option></select>
          </div>
          <label class="switch-row set-row">
            <span class="switch-text"><span class="switch-title">Reduced Motion</span><span class="switch-desc">Disables decorative icon movement and screen slide choreography</span></span>
            <input class="switch" type="checkbox" role="switch" switch id="setReducedMotion" ${appState.reducedMotion ? 'checked' : ''}>
          </label>
          <label class="switch-row set-row">
            <span class="switch-text"><span class="switch-title">Compact Sidebar on Launch</span><span class="switch-desc">Start collapsed to icon-only rail on laptops</span></span>
            <input class="switch" type="checkbox" role="switch" switch ${appState.collapsed ? 'checked' : ''}>
          </label>
        </div>`,
      models: `
        <h2 style="margin:0;font-size:18px;">Local Models</h2>
        <div class="set-card">
          <div class="set-row">
            <div><strong>Velora-Pro 1.7B (BF16)</strong><div class="mono" style="font-size:11.5px;color:var(--text-muted);">3.4 GB disk · 4.8 GB VRAM · Full emotion prompts</div></div>
            <span class="badge badge-success">&#10003; Loaded</span>
          </div>
          <div class="set-row">
            <div><strong>Velora-Fast 0.6B (FP16)</strong><div class="mono" style="font-size:11.5px;color:var(--text-muted);">1.2 GB disk · 1.9 GB VRAM · Low-latency draft</div></div>
            <button type="button" class="btn btn-secondary btn-sm" data-toast="Switched active model to Velora-Fast 0.6B">Load Model</button>
          </div>
        </div>`,
      about: `
        <div class="set-card" style="align-items:center;text-align:center;padding:32px 24px;">
          <img src="../../brand/logo/velora-logo-stacked.svg" alt="VELORA — Voice, Reimagined." style="width:180px;">
          <p style="margin:4px 0 0;color:var(--text-secondary);font-size:13px;">Interactive Design Prototype · Version 1.0.0</p>
          <p style="margin:0;color:var(--text-muted);font-size:12px;">Local-first AI voice and audio creative studio for Windows Desktop.</p>
          <button type="button" class="btn btn-secondary btn-sm" id="aboutReplayIntro">Replay Launch Intro</button>
        </div>`,
    };
    const defaultBody = `
      <h2 style="margin:0;font-size:18px;">${window.VELORA_DATA.settingsCats.find(c => c.id === cat)?.label || 'General'}</h2>
      <div class="set-card">
        <div class="set-row">
          <div><strong style="font-size:13px;">Workspace Storage Location</strong><div class="mono" style="font-size:11.5px;color:var(--text-muted);">D:\\VELORA\\Workspace\\</div></div>
          <button type="button" class="btn btn-secondary btn-sm" data-toast="Browse folder dialog (prototype)">Change…</button>
        </div>
        <div class="set-row">
          <div><strong style="font-size:13px;">Model Cache Directory</strong><div class="mono" style="font-size:11.5px;color:var(--text-muted);">D:\\VELORA\\Models\\ (18.4 GB free)</div></div>
          <button type="button" class="btn btn-secondary btn-sm" data-toast="Opened folder in Explorer (prototype)">Open</button>
        </div>
        <label class="switch-row set-row">
          <span class="switch-text"><span class="switch-title">Load AI models on demand</span><span class="switch-desc">Keeps startup launch fast (~2 s) without blocking UI</span></span>
          <input class="switch" type="checkbox" role="switch" switch checked>
        </label>
        <label class="switch-row set-row">
          <span class="switch-text"><span class="switch-title">Local-only privacy mode</span><span class="switch-desc">Block all outbound telemetry and cloud requests</span></span>
          <input class="switch" type="checkbox" role="switch" switch checked>
        </label>
      </div>`;

    return `
      <div class="set-layout">
        <nav class="set-nav scroll-y" aria-label="Settings categories">
          <div class="overline" style="padding:2px 10px 6px;">Categories</div>
          ${window.VELORA_DATA.settingsCats.map(c => `
            <button type="button" class="scene-item ${cat === c.id ? 'is-active' : ''}" data-set-cat="${c.id}">${c.label}</button>`).join('')}
        </nav>
        <div class="set-body scroll-y">
          <div class="set-inner">
            ${appState.viewState === 'warning' ? `<div class="banner banner-warning"><span>&#9888;</span><span>Storage volume <code>D:\\VELORA\\Models\\</code> has less than 20 GB free. Clear unused model caches before downloading new checkpoints.</span></div>` : ''}
            ${bodyMap[cat] || defaultBody}
          </div>
        </div>
      </div>`;
  },
};
