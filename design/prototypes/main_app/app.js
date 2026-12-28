/* ============================================================================
   VELORA — Interactive Prototype Controller
   ============================================================================ */

(() => {
  const initialScreen = document.body.dataset.initialScreen || 'generate';
  const skipIntro = document.body.dataset.skipIntro === 'true';

  const appState = {
    screen: initialScreen,
    viewState: 'normal', // normal | loading | empty | warning | error
    collapsed: false,
    reducedMotion: window.matchMedia('(prefers-reduced-motion: reduce)').matches,
    script: 'When silence settles across the observatory dome, [pause 0.4s] every distant harmonic becomes unmistakably clear. Tonight, we listen closer than ever before.',
    genVoice: 'elena',
    activeHistory: 0,
    activeVoice: 'elena',
    voiceFilter: 'All',
    activeEmotion: 'calm',
    exprModel: 'pro',
    activeLine: 0,
    activeDub: 0,
    dubPos: 19,
    apiRunning: true,
    devTab: 'overview',
    settingsCat: 'general',
  };

  const wavePlayers = {};
  let dubInterval = null;

  const viewport = document.getElementById('viewport');
  const appFrame = document.getElementById('appFrame');
  const headerTitle = document.getElementById('headerTitle');
  const headerBreadcrumb = document.getElementById('headerBreadcrumb');
  const toastStack = document.getElementById('toastStack');

  /* ---------- Toast Notifications ---------- */
  function showToast(title, desc = '', type = 'info') {
    const colorMap = {
      success: 'badge-success',
      warning: 'badge-warning',
      error: 'badge-error',
      info: 'badge-cyan',
    };
    const glyphMap = { success: '&#10003;', warning: '&#9888;', error: '&#10005;', info: '&#9432;' };
    const el = document.createElement('div');
    el.className = 'toast';
    el.innerHTML = `<span class="badge ${colorMap[type] || 'badge-cyan'}" style="height:20px;padding:0 6px;">${glyphMap[type] || '&#9432;'}</span><div><div class="toast-title">${title}</div>${desc ? `<div class="toast-desc">${desc}</div>` : ''}</div>`;
    toastStack.appendChild(el);
    setTimeout(() => { el.style.opacity = '0'; el.style.transition = 'opacity 180ms'; setTimeout(() => el.remove(), 200); }, 2800);
  }

  /* ---------- Launch Intro Sequence (~2.1s unskippable) ---------- */
  function runIntro() {
    const overlay = document.getElementById('introOverlay');
    const bar = document.getElementById('introBar');
    const step = document.getElementById('introStep');
    if (!overlay) return;
    overlay.style.display = '';
    overlay.style.transition = '';
    void overlay.offsetWidth;
    overlay.classList.remove('is-done');
    // Restart intro animations cleanly
    overlay.querySelectorAll('.intro-logo,.intro-word,.intro-tag,.intro-status').forEach(el => {
      el.style.animation = 'none';
      void el.offsetWidth;
      el.style.animation = '';
    });
    const steps = [
      [12, 'Loading configuration…'],
      [34, 'Opening local database…'],
      [58, 'Connecting model manager…'],
      [78, 'Verifying storage paths…'],
      [94, 'Indexing voice library…'],
      [100, 'Studio ready'],
    ];
    let i = 0;
    bar.style.width = '0%';
    const iv = setInterval(() => {
      const [pct, txt] = steps[i++];
      bar.style.width = `${pct}%`;
      step.textContent = txt;
      if (i >= steps.length) {
        clearInterval(iv);
        setTimeout(() => overlay.classList.add('is-done'), 320);
      }
    }, 320);
  }

  /* ---------- Waveform Canvas Engine ---------- */
  function genBars(seed, count) {
    let s = seed * 9973;
    const rand = () => { s = (s * 16807) % 2147483647; return (s - 1) / 2147483646; };
    return Array.from({ length: count }, (_, i) => {
      const env = Math.sin((i / count) * Math.PI);
      const speech = 0.2 + 0.8 * Math.abs(Math.sin(i * 0.27 + seed));
      return Math.max(0.12, Math.min(1, env * 0.45 + speech * 0.42 + rand() * 0.22));
    });
  }

  function formatTime(sec) {
    const m = Math.floor(sec / 60);
    const s = Math.floor(sec % 60);
    return `${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}`;
  }

  function drawWaveform(id) {
    const canvas = document.getElementById(id);
    if (!canvas) return;
    const state = wavePlayers[id] || (wavePlayers[id] = {
      bars: genBars(Number(canvas.dataset.seed) || 42, id === 'workWave' ? 110 : 68),
      progress: id === 'genWave' ? 0.34 : id === 'workWave' ? 0.22 : 0.18,
      dur: id === 'workWave' ? 48 : id === 'genWave' ? 11 : 8,
      playing: false,
      raf: null,
      last: 0,
    });
    const ctx = canvas.getContext('2d');
    const dpr = window.devicePixelRatio || 1;
    const w = canvas.clientWidth;
    const h = canvas.clientHeight;
    if (!w || !h) return;
    if (canvas.width !== Math.round(w * dpr) || canvas.height !== Math.round(h * dpr)) {
      canvas.width = Math.round(w * dpr);
      canvas.height = Math.round(h * dpr);
    }
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.clearRect(0, 0, w, h);
    const step = w / state.bars.length;
    state.bars.forEach((amp, i) => {
      const p = i / state.bars.length;
      const bh = Math.max(4, amp * (h - 10));
      const x = i * step + 1;
      const y = (h - bh) / 2;
      if (p <= state.progress) {
        ctx.fillStyle = p > state.progress - 0.06 ? '#38BDF8' : '#7B6CF6';
      } else {
        ctx.fillStyle = 'rgba(166, 176, 195, 0.25)';
      }
      ctx.beginPath();
      ctx.roundRect(x, y, Math.max(2, step - 2.2), bh, 2);
      ctx.fill();
    });
    const px = state.progress * w;
    ctx.fillStyle = '#38BDF8';
    ctx.fillRect(px - 1, 2, 2, h - 4);
    const timeEl = document.getElementById(`${id}Time`);
    if (timeEl) timeEl.textContent = `${formatTime(state.progress * state.dur)} / ${formatTime(state.dur)}`;
  }

  function toggleWavePlay(id, btn) {
    const st = wavePlayers[id];
    if (!st) return;
    st.playing = !st.playing;
    st.last = 0;
    const iconSvg = st.playing
      ? '<svg viewBox="0 0 24 24" fill="currentColor" style="width:15px;height:15px;"><rect x="7" y="5" width="3.5" height="14" rx="1"/><rect x="13.5" y="5" width="3.5" height="14" rx="1"/></svg>'
      : '<svg viewBox="0 0 24 24" fill="currentColor" style="width:15px;height:15px;"><path d="M8 5.5v13l11-6.5Z"/></svg>';
    if (btn) btn.innerHTML = iconSvg;

    function tick(now) {
      if (!st.playing) return;
      if (st.last) st.progress += (now - st.last) / (st.dur * 1000);
      st.last = now;
      if (st.progress >= 1) {
        st.progress = 0;
        st.playing = false;
        if (btn) btn.innerHTML = '<svg viewBox="0 0 24 24" fill="currentColor" style="width:15px;height:15px;"><path d="M8 5.5v13l11-6.5Z"/></svg>';
      }
      drawWaveform(id);
      if (st.playing) st.raf = requestAnimationFrame(tick);
    }
    if (st.playing) st.raf = requestAnimationFrame(tick);
    else cancelAnimationFrame(st.raf);
  }

  /* ---------- Slider Value Sync ---------- */
  function syncSliders(root) {
    root.querySelectorAll('input[type="range"].slider').forEach(el => {
      const update = () => {
        el.style.setProperty('--attr-min', el.min || 0);
        el.style.setProperty('--attr-max', el.max || 100);
        el.style.setProperty('--control-value', el.value);
        const out = root.querySelector(`[data-val-for="${el.id}"]`);
        if (out && !el.disabled) {
          const v = Number(el.value);
          const f = el.dataset.fmt;
          out.textContent = f === 'speed' ? `${(v / 100).toFixed(2)}×`
            : f === 'ms' ? `${v} ms`
            : f === 'db' ? `${v} dB`
            : f === 'lufs' ? `${v} LUFS`
            : `${v}%`;
        }
      };
      update();
      el.addEventListener('input', update);
    });
  }

  /* ---------- Render Active Screen ---------- */
  function renderScreen(animate = true) {
    // Stop any running dubbing playback when leaving screen
    if (dubInterval) { clearInterval(dubInterval); dubInterval = null; }
    Object.values(wavePlayers).forEach(p => { p.playing = false; cancelAnimationFrame(p.raf); });

    const info = window.VELORA_DATA.meta[appState.screen] || window.VELORA_DATA.meta.generate;
    headerTitle.textContent = info.title;
    headerBreadcrumb.textContent = info.crumb;

    document.querySelectorAll('[data-nav]').forEach(btn => {
      if (btn.classList.contains('nav-item')) {
        if (btn.dataset.nav === appState.screen) btn.setAttribute('aria-current', 'page');
        else btn.removeAttribute('aria-current');
      }
    });

    const isFullState = ['loading', 'empty', 'error'].includes(appState.viewState);
    const html = isFullState
      ? window.VELORA_SCREENS.renderStateView(appState.screen, appState.viewState)
      : window.VELORA_SCREENS[appState.screen](appState);

    viewport.innerHTML = `<div class="screen-root ${animate && !appState.reducedMotion ? 'is-entering' : ''}">${html}</div>`;
    syncSliders(viewport);
    viewport.querySelectorAll('canvas[data-seed]').forEach(c => drawWaveform(c.id));
    wireScreenEvents();
  }

  /* ---------- Screen-Specific Interactivity ---------- */
  function wireScreenEvents() {
    viewport.querySelectorAll('[data-reset-state]').forEach(b => {
      b.addEventListener('click', () => { appState.viewState = 'normal'; renderScreen(true); });
    });
    viewport.querySelectorAll('[data-toast]').forEach(b => {
      b.addEventListener('click', () => showToast(b.dataset.toast, '', 'info'));
    });
    viewport.querySelectorAll('[data-copy]').forEach(b => {
      b.addEventListener('click', () => {
        navigator.clipboard?.writeText(b.dataset.copy).catch(() => {});
        showToast('Copied to clipboard', b.dataset.copy, 'success');
      });
    });
    viewport.querySelectorAll('[data-open-export]').forEach(b => {
      b.addEventListener('click', () => {
        const input = document.getElementById('exportFileName');
        if (input) input.value = b.dataset.openExport;
        document.getElementById('exportDialog').showModal();
      });
    });

    // Waveforms
    viewport.querySelectorAll('[data-wave-play]').forEach(b => {
      b.addEventListener('click', () => toggleWavePlay(b.dataset.wavePlay, b));
    });
    viewport.querySelectorAll('[data-wave-scrub]').forEach(wrap => {
      wrap.addEventListener('click', e => {
        const id = wrap.dataset.waveScrub;
        const st = wavePlayers[id]; if (!st) return;
        const r = wrap.getBoundingClientRect();
        st.progress = Math.max(0, Math.min(1, (e.clientX - r.left) / r.width));
        drawWaveform(id);
      });
    });

    // Generate screen
    const scriptEl = document.getElementById('genScript');
    if (scriptEl) {
      const updateCount = () => {
        appState.script = scriptEl.value;
        const chars = scriptEl.value.length;
        const est = Math.max(1, Math.round(chars / 18));
        const badge = document.getElementById('genCharCount');
        if (badge) badge.textContent = `${chars} chars · ~${est}s`;
      };
      updateCount();
      scriptEl.addEventListener('input', updateCount);
      viewport.querySelectorAll('[data-insert]').forEach(chip => {
        chip.addEventListener('click', () => {
          scriptEl.value = `${scriptEl.value.trim()} ${chip.dataset.insert} `;
          scriptEl.dispatchEvent(new Event('input'));
          scriptEl.focus();
        });
      });
      document.getElementById('clearScriptBtn')?.addEventListener('click', () => {
        scriptEl.value = ''; scriptEl.dispatchEvent(new Event('input')); scriptEl.focus();
      });
      document.getElementById('genVoiceSel')?.addEventListener('change', e => {
        appState.genVoice = e.target.value;
      });
      const triggerGen = () => {
        const btn = document.getElementById('generateBtn');
        const stText = document.getElementById('genStatusText');
        const pWrap = document.getElementById('genProgressWrap');
        const pFill = document.getElementById('genProgressFill');
        if (!btn || btn.disabled) return;
        btn.disabled = true;
        pWrap.style.display = 'block';
        const stages = [[24, 'Tokenizing script…'], [62, 'Synthesizing prosody…'], [88, 'Mastering −16 LUFS…'], [100, 'Complete · CUDA BF16']];
        let step = 0;
        const iv = setInterval(() => {
          const [pct, txt] = stages[step++];
          pFill.style.width = `${pct}%`;
          stText.textContent = txt;
          if (step >= stages.length) {
            clearInterval(iv);
            setTimeout(() => {
              btn.disabled = false;
              pWrap.style.display = 'none';
              pFill.style.width = '0%';
              stText.innerHTML = '<span class="status-dot ok" style="margin-right:6px;"></span>Local model ready · CUDA BF16';
              const vObj = window.VELORA_DATA.voices.find(v => v.id === appState.genVoice) || window.VELORA_DATA.voices[0];
              window.VELORA_DATA.history.unshift({ id: `h${Date.now()}`, text: (appState.script || 'New take').slice(0, 48) + '…', voice: vObj.name.split(' ')[0], dur: '00:11.8', time: 'Just now' });
              if (wavePlayers.genWave) { wavePlayers.genWave.bars = genBars(Date.now() % 97, 68); wavePlayers.genWave.progress = 0; drawWaveform('genWave'); }
              showToast('Speech generated', `${vObj.name} · 48 kHz WAV ready`, 'success');
              appState.activeHistory = 0;
              renderScreen(false);
            }, 260);
          }
        }, 340);
      };
      document.getElementById('generateBtn')?.addEventListener('click', triggerGen);
      document.getElementById('regenBtn')?.addEventListener('click', triggerGen);
      viewport.querySelectorAll('[data-history]').forEach(b => {
        b.addEventListener('click', () => { appState.activeHistory = Number(b.dataset.history); renderScreen(false); });
      });
    }

    // Voice Lab
    viewport.querySelectorAll('[data-voice-filter]').forEach(b => {
      b.addEventListener('click', () => { appState.voiceFilter = b.dataset.voiceFilter; renderScreen(false); });
    });
    viewport.querySelectorAll('[data-select-voice]').forEach(b => {
      b.addEventListener('click', () => { appState.activeVoice = b.dataset.selectVoice; renderScreen(false); });
    });
    viewport.querySelectorAll('[data-use-voice]').forEach(b => {
      b.addEventListener('click', () => { appState.genVoice = b.dataset.useVoice; navigate('generate'); showToast('Voice selected for Generate', '', 'success'); });
    });
    document.getElementById('recordRefBtn')?.addEventListener('click', e => {
      const btn = e.currentTarget;
      const rec = btn.classList.toggle('btn-danger');
      btn.classList.toggle('btn-secondary', !rec);
      btn.textContent = rec ? '● Stop Recording (00:04)' : 'Record Audio';
      if (rec) showToast('Recording preview active', 'Speak cleanly 15–30 cm from your mic', 'warning');
    });

    // Expression Lab
    viewport.querySelectorAll('[data-emotion]').forEach(b => {
      b.addEventListener('click', () => { appState.activeEmotion = b.dataset.emotion; renderScreen(false); });
    });
    document.getElementById('exprModelSel')?.addEventListener('change', e => {
      appState.exprModel = e.target.value; renderScreen(false);
    });

    // Dialogue Studio
    viewport.querySelectorAll('[data-select-line]').forEach(el => {
      el.addEventListener('click', () => {
        if (Number(el.dataset.selectLine) === appState.activeLine) return;
        appState.activeLine = Number(el.dataset.selectLine);
        renderScreen(false);
      });
    });
    document.getElementById('addDialogueLineBtn')?.addEventListener('click', () => {
      window.VELORA_DATA.dialogueLines.push({ id: `l${Date.now()}`, char: 'Elena', voice: 'Elena — Documentary', color: '#7B6CF6', emotion: 'Calm', dur: '00:03.2', text: 'Send the confirmation packet to the north array.' });
      appState.activeLine = window.VELORA_DATA.dialogueLines.length - 1;
      renderScreen(false);
    });

    // Dubbing Studio
    viewport.querySelectorAll('[data-dub-clip]').forEach(c => {
      c.addEventListener('click', () => { appState.activeDub = Number(c.dataset.dubClip); renderScreen(false); });
    });
    document.getElementById('timelineRuler')?.addEventListener('click', e => {
      const r = e.currentTarget.getBoundingClientRect();
      appState.dubPos = Math.max(0, Math.min(99, ((e.clientX - r.left) / r.width) * 100));
      const ph = document.getElementById('dubPlayhead');
      const tc = document.getElementById('dubTimecode');
      if (ph) ph.style.left = `${appState.dubPos}%`;
      if (tc) tc.textContent = `${formatTime((appState.dubPos / 100) * 42)}.${String(Math.floor(Math.random() * 99)).padStart(2, '0')} / 00:42.00`;
    });
    document.getElementById('dubPlayBtn')?.addEventListener('click', e => {
      const btn = e.currentTarget;
      if (dubInterval) { clearInterval(dubInterval); dubInterval = null; btn.innerHTML = '&#9654; Play'; return; }
      btn.textContent = '⏸ Pause';
      dubInterval = setInterval(() => {
        appState.dubPos = (appState.dubPos + 0.45) % 99;
        const ph = document.getElementById('dubPlayhead');
        const tc = document.getElementById('dubTimecode');
        if (ph) ph.style.left = `${appState.dubPos}%`;
        if (tc) tc.textContent = `${formatTime((appState.dubPos / 100) * 42)}.00 / 00:42.00`;
      }, 60);
    });

    // Developer Hub
    viewport.querySelectorAll('[data-dev-tab]').forEach(b => {
      b.addEventListener('click', () => { appState.devTab = b.dataset.devTab; renderScreen(false); });
    });
    document.getElementById('toggleApiBtn')?.addEventListener('click', () => {
      appState.apiRunning = !appState.apiRunning;
      showToast(appState.apiRunning ? 'Local API server started' : 'Local API server stopped', 'http://127.0.0.1:8742/v1', appState.apiRunning ? 'success' : 'warning');
      renderScreen(false);
    });

    // Settings
    viewport.querySelectorAll('[data-set-cat]').forEach(b => {
      b.addEventListener('click', () => { appState.settingsCat = b.dataset.setCat; renderScreen(false); });
    });
    document.getElementById('setReducedMotion')?.addEventListener('change', e => {
      appState.reducedMotion = e.target.checked;
      document.documentElement.classList.toggle('reduced-motion', appState.reducedMotion);
      showToast(appState.reducedMotion ? 'Reduced motion enabled' : 'Full motion enabled');
    });
    document.getElementById('aboutReplayIntro')?.addEventListener('click', runIntro);
  }

  /* ---------- Navigation & Shell Controls ---------- */
  function navigate(target) {
    if (!window.VELORA_SCREENS[target]) return;
    appState.screen = target;
    renderScreen(true);
  }

  document.querySelectorAll('[data-nav]').forEach(btn => {
    btn.addEventListener('click', e => {
      e.preventDefault();
      navigate(btn.dataset.nav);
    });
  });

  function toggleSidebar() {
    appState.collapsed = !appState.collapsed;
    appFrame.classList.toggle('is-collapsed', appState.collapsed);
    const exp = document.getElementById('expandBtn');
    if (exp) exp.hidden = !appState.collapsed;
    setTimeout(() => viewport.querySelectorAll('canvas[data-seed]').forEach(c => drawWaveform(c.id)), 280);
  }
  document.getElementById('collapseBtn')?.addEventListener('click', toggleSidebar);
  document.getElementById('expandBtn')?.addEventListener('click', toggleSidebar);

  // State switcher popover
  document.getElementById('stateButtons')?.addEventListener('click', e => {
    const b = e.target.closest('[data-state]');
    if (!b) return;
    appState.viewState = b.dataset.state;
    document.getElementById('statePopover')?.hidePopover?.();
    renderScreen(true);
  });
  document.getElementById('replayIntroBtn')?.addEventListener('click', () => {
    document.getElementById('statePopover')?.hidePopover?.();
    runIntro();
  });

  // Export dialog return handler
  const exportDlg = document.getElementById('exportDialog');
  exportDlg?.addEventListener('close', () => {
    if (exportDlg.returnValue === 'export') {
      const name = document.getElementById('exportFileName').value || 'velora_export';
      showToast('Export completed', `${name} saved to Exports folder`, 'success');
    }
    exportDlg.returnValue = '';
  });

  // Keyboard shortcuts
  window.addEventListener('keydown', e => {
    if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'b') {
      e.preventDefault(); toggleSidebar();
    }
    if ((e.ctrlKey || e.metaKey) && e.key === 'Enter' && appState.screen === 'generate') {
      document.getElementById('generateBtn')?.click();
    }
  });

  window.addEventListener('resize', () => {
    viewport.querySelectorAll('canvas[data-seed]').forEach(c => drawWaveform(c.id));
  });

  // Support query param ?state=warning etc. for direct state inspection
  const params = new URLSearchParams(window.location.search);
  if (params.get('state')) appState.viewState = params.get('state');
  if (params.get('screen') && window.VELORA_SCREENS[params.get('screen')]) appState.screen = params.get('screen');
  if (appState.reducedMotion) document.documentElement.classList.add('reduced-motion');

  renderScreen(false);
  if (skipIntro || params.get('skipIntro') === '1') {
    const ov = document.getElementById('introOverlay');
    if (ov) { ov.style.transition = 'none'; ov.style.display = 'none'; ov.classList.add('is-done'); }
  } else {
    runIntro();
  }
})();
