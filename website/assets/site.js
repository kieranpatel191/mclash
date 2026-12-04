(() => {
  const $ = (selector) => document.querySelector(selector);
  const all = (selector) => [...document.querySelectorAll(selector)];
  const icons = () => window.lucide?.createIcons();
  const rev = document.body?.dataset?.assetRev ? `?v=${document.body.dataset.assetRev}` : '';
  icons();

  const menu = $('.menu-toggle');
  const closeMenu = () => {
    menu?.setAttribute('aria-expanded', 'false');
    $('.site-header')?.removeAttribute('data-menu-open');
  };
  menu?.addEventListener('click', () => {
    const open = menu.getAttribute('aria-expanded') !== 'true';
    menu.setAttribute('aria-expanded', String(open));
    $('.site-header').setAttribute('data-menu-open', String(open));
  });
  all('#site-nav a').forEach(link => {
    link.addEventListener('click', closeMenu);
    if (link.getAttribute('href') === location.pathname) link.setAttribute('aria-current', 'page');
  });
  document.addEventListener('keydown', event => {
    if (event.key === 'Escape' && menu?.getAttribute('aria-expanded') === 'true') {
      closeMenu();
      menu.focus();
    }
  });

  function tabs(selector, onSelect) {
    const buttons = all(selector);
    if (!buttons.length) return;
    const select = button => {
      buttons.forEach(item => {
        item.setAttribute('aria-selected', String(item === button));
        item.tabIndex = item === button ? 0 : -1;
      });
      onSelect(button);
    };
    buttons.forEach((button, index) => {
      button.addEventListener('click', () => select(button));
      button.addEventListener('keydown', event => {
        let next;
        if (event.key === 'ArrowRight') next = (index + 1) % buttons.length;
        if (event.key === 'ArrowLeft') next = (index - 1 + buttons.length) % buttons.length;
        if (event.key === 'Home') next = 0;
        if (event.key === 'End') next = buttons.length - 1;
        if (next === undefined) return;
        event.preventDefault();
        buttons[next].focus();
        select(buttons[next]);
      });
    });
  }

  // Screen 1 Autoplay Cinema Stage Controls (Tangtang Voiceover + Chapters + Progress)
  const filmStage = $('#film-stage');
  const filmVideo = $('#hero-autoplay-video');
  const filmSoundOverlay = $('#film-sound-overlay');
  const filmAudioBtn = $('#film-audio-toggle');
  const filmAudioLabel = $('#film-audio-label');
  const filmPlayBtn = $('#film-play-toggle');
  const filmFullscreenBtn = $('#film-fullscreen-btn');
  const filmProgress = $('#film-progress');
  const filmProgressFill = $('#film-progress-fill');
  const filmTimecode = $('#film-timecode');
  const chapterBtns = all('[data-film-seek]');

  const fmtSec = (sec) => {
    const s = Math.max(0, Math.floor(Number.isFinite(sec) ? sec : 0));
    const m = String(Math.floor(s / 60)).padStart(2, '0');
    const r = String(s % 60).padStart(2, '0');
    return `${m}:${r}`;
  };

  if (filmVideo && filmStage) {
    let userUnmutedOnce = false;
    const syncFilmUi = () => {
      const muted = filmVideo.muted;
      const paused = filmVideo.paused;
      filmStage.dataset.muted = String(muted);
      filmStage.dataset.paused = String(paused);
      if (filmAudioBtn && filmAudioLabel) {
        filmAudioBtn.setAttribute('aria-pressed', String(!muted));
        filmAudioLabel.textContent = muted ? '开启糖糖原声导览' : '糖糖原声播放中 · 静音';
        const iconEl = filmAudioBtn.querySelector('svg, i');
        if (iconEl) iconEl.remove();
        const nextIcon = document.createElement('i');
        nextIcon.dataset.lucide = muted ? 'volume-x' : 'volume-2';
        filmAudioBtn.prepend(nextIcon);
      }
      if (filmPlayBtn) {
        filmPlayBtn.innerHTML = '';
        const pIcon = document.createElement('i');
        pIcon.dataset.lucide = paused ? 'play' : 'pause';
        filmPlayBtn.append(pIcon);
      }
      icons();
    };

    const updateFilmTime = () => {
      const dur = Number.isFinite(filmVideo.duration) && filmVideo.duration > 0 ? filmVideo.duration : 57;
      const cur = filmVideo.currentTime || 0;
      const pct = Math.min(100, Math.max(0, (cur / dur) * 100));
      if (filmProgressFill) filmProgressFill.style.width = `${pct.toFixed(2)}%`;
      if (filmProgress) filmProgress.setAttribute('aria-valuenow', String(Math.round(pct)));
      if (filmTimecode) filmTimecode.textContent = `${fmtSec(cur)} / ${fmtSec(dur)}`;
      chapterBtns.forEach((btn, idx) => {
        const start = Number(btn.dataset.filmSeek || 0);
        const nextStart = idx + 1 < chapterBtns.length ? Number(chapterBtns[idx + 1].dataset.filmSeek || dur) : dur + 1;
        btn.classList.toggle('is-active', cur >= start - 0.25 && cur < nextStart - 0.25);
      });
    };

    const unmuteFrom = (seekToStartIfFirstTime = false) => {
      if (seekToStartIfFirstTime && !userUnmutedOnce) {
        try { filmVideo.currentTime = 0; } catch {}
      }
      userUnmutedOnce = true;
      filmVideo.muted = false;
      filmVideo.volume = 1;
      filmVideo.play?.().catch(() => {});
      syncFilmUi();
    };

    // Ensure immediate silent autoplay on page entry (unless reduced-motion is preferred)
    if (matchMedia('(prefers-reduced-motion: reduce)').matches) {
      filmVideo.removeAttribute('autoplay');
      filmVideo.pause?.();
    } else {
      filmVideo.play?.().catch(() => {});
    }
    syncFilmUi();
    updateFilmTime();

    filmSoundOverlay?.addEventListener('click', () => unmuteFrom(true));
    filmAudioBtn?.addEventListener('click', () => {
      if (filmVideo.muted) {
        unmuteFrom(true);
      } else {
        filmVideo.muted = true;
        syncFilmUi();
      }
    });
    filmVideo.addEventListener('click', () => {
      if (filmVideo.muted) {
        unmuteFrom(true);
      } else if (filmVideo.paused) {
        filmVideo.play?.().catch(() => {});
      } else {
        filmVideo.pause?.();
      }
    });
    filmPlayBtn?.addEventListener('click', () => {
      if (filmVideo.paused) {
        filmVideo.play?.().catch(() => {});
      } else {
        filmVideo.pause?.();
      }
    });
    const seekFilmTo = (targetSec) => {
      try { filmVideo.currentTime = targetSec; } catch {}
      if (targetSec > 0.5 && Math.abs((filmVideo.currentTime || 0) - targetSec) > 1.2) {
        const onReady = () => {
          try { filmVideo.currentTime = targetSec; } catch {}
          updateFilmTime();
        };
        filmVideo.addEventListener('canplay', onReady, { once: true });
      }
    };
    chapterBtns.forEach(btn => btn.addEventListener('click', () => {
      const targetSec = Number(btn.dataset.filmSeek || 0);
      userUnmutedOnce = true;
      filmVideo.muted = false;
      filmVideo.volume = 1;
      seekFilmTo(targetSec);
      filmVideo.play?.().catch(() => {});
      syncFilmUi();
      updateFilmTime();
    }));
    filmProgress?.addEventListener('click', event => {
      const rect = filmProgress.getBoundingClientRect();
      if (!rect.width) return;
      const ratio = Math.min(1, Math.max(0, (event.clientX - rect.left) / rect.width));
      const dur = Number.isFinite(filmVideo.duration) && filmVideo.duration > 0 ? filmVideo.duration : 57;
      seekFilmTo(ratio * dur);
      updateFilmTime();
    });
    filmFullscreenBtn?.addEventListener('click', () => {
      if (filmVideo.requestFullscreen) filmVideo.requestFullscreen();
      else if (filmVideo.webkitEnterFullscreen) filmVideo.webkitEnterFullscreen();
    });
    filmVideo.addEventListener('timeupdate', updateFilmTime);
    filmVideo.addEventListener('loadedmetadata', updateFilmTime);
    filmVideo.addEventListener('play', syncFilmUi);
    filmVideo.addEventListener('pause', syncFilmUi);
    filmVideo.addEventListener('volumechange', syncFilmUi);
  }

  // 5-Tab Real v0.9.18 Product Anatomy Showcase
  const showcases = {
    cockpit: [
      `/assets/media/showcase-cockpit.jpg${rev}`,
      'Mclash 极简三层主控舱与局部放大拆解',
      'MINIMALIST COCKPIT · 642PX ZERO-SCROLL',
      '主开关、档位与双专线归位同一视口。',
      '第 1 层主控水体舱统管连断与国内外智能分流；第 2 层并列 AI 护航与流媒体解锁；第 3 层等高收纳实时网速、出口核验与套餐余量。',
      [['4 → 10', '清爽侧栏支持一键展开专业页签'], ['1 步联动', '点开护航自动晋升原生 TUN 不断流']],
    ],
    aishield: [
      `/assets/media/showcase-ai-shield.jpg${rev}`,
      'Mclash AI 护航四大正交核心板块工作台展板',
      'AI SHIELD · :27890 & TWO-HOP RESIDENTIAL',
      '四大核心板块，把专线、两跳家宽、断网保护与遥测静默一次理清。',
      '围绕「① AI 专线护航 (:27890 与独享静态家宽两跳) · ② AI 环境与 IP 净度检测 · ③ 可独立开关的自动断网保护 · ④ AI 隐私遥测静默」构建实时状态机。',
      [[':27890', '日常高速梯子 → 独享静态家宽两跳中转'], ['可开关', '自动断网保护 + 1 秒恢复 AI 联网横幅']],
    ],
    purity: [
      `/assets/media/showcase-purity-telemetry.jpg${rev}`,
      'Mclash v0.9.18 真实界面：98 分六域净度体检与四层遥测静默',
      'PURITY & TELEMETRY · 98 A+ MEMORY AUDIT',
      '98 分六域同源核验，配合 7 款主流工具四层遥测静默。',
      '并发核验 OpenAI、Claude、Gemini 等 6 大核心域出口同源性与住宅属性（全程 0 明文 IP 落盘）；一键静默 Claude Code、Cursor、Codex 后台遥测并留存 SHA-256 快照。',
      [['98 分 · A+', '6 大核心域同源核验，0 明文 IP 写入磁盘'], ['SHA-256', '每次改写配置前自动备份，一键逐字节还原']],
    ],
    updater: [
      `/assets/media/showcase-tun-updater.jpg${rev}`,
      'Mclash v0.9.18 真实界面：虚拟网卡双向同步与应用内双阶段 SHA-256 更新中心',
      'NATIVE TUN SYNC & IN-APP SHA-256 UPDATER',
      '虚拟网卡实时双向同步，新版本应用内双阶段验签直装。',
      '开启 AI 护航自动晋升虚拟网卡（TUN）并与「工具 → 网络」实时同步；首页顶栏小蓝点提醒配合「工具 → 关于」进度条下载，经双阶段 SHA-256 校验后直接拉起安装。',
      [['双向同步', '首页护航与网络面板虚拟网卡状态实时一致'], ['2 阶验签', '落盘与挂载前双重 SHA-256 防篡改校验']],
    ],
    blueprint: [
      `/assets/media/showcase-blueprint.jpg${rev}`,
      'Mclash 五擎合一底座与四路确定性分流蓝图',
      'ARCHITECTURE BLUEPRINT · 5 ENGINES UNIFIED',
      '五套独立工程底座，咬合于一份公证安装包。',
      'Flutter 极简视图层、Rust 零拷贝 IPC、定制 mihomo 1.19.34-mclash.1 内核、无头 Swift 审计核与 SQLite 时序评分库协同运转，通过 582+ 项自动化测试门禁。',
      [['0 残留', '原生 SCDynamicStore 动态管理虚拟网卡 DNS'], ['60,000+', 'Geosite-CN 权威国内域名置顶护网银']],
    ],
  };
  tabs('[data-showcase]', button => {
    const item = showcases[button.dataset.showcase];
    if (!item) return;
    const [src, alt, kicker, heading, desc, pills] = item;
    $('#showcase-img').src = src;
    $('#showcase-img').alt = alt;
    $('#showcase-kicker').textContent = kicker;
    $('#showcase-heading').textContent = heading;
    $('#showcase-desc').textContent = desc;
    $('#showcase-pills').innerHTML = pills.map(([num, text]) => `<span><b>${num}</b>${text}</span>`).join('');
    $('#showcase-panel').setAttribute('aria-labelledby', button.id);
    if ($('#lightbox-img')) {
      $('#lightbox-img').src = src;
      $('#lightbox-caption').textContent = alt;
    }
  });

  const lightbox = $('#showcase-lightbox');
  const openLightboxWith = (src, caption) => {
    if (!lightbox || typeof lightbox.showModal !== 'function') return;
    $('#lightbox-img').src = src;
    $('#lightbox-caption').textContent = caption || '';
    lightbox.showModal();
  };
  const openLightbox = () => openLightboxWith($('#showcase-img').src, $('#showcase-img').alt);
  $('#open-lightbox')?.addEventListener('click', openLightbox);
  $('#showcase-zoom-trigger')?.addEventListener('click', openLightbox);
  all('[data-zoom-src]').forEach(plate => plate.addEventListener('click', () => {
    openLightboxWith(plate.dataset.zoomSrc, plate.dataset.zoomAlt || '');
  }));
  $('#close-lightbox')?.addEventListener('click', () => lightbox?.close());
  lightbox?.addEventListener('click', event => {
    if (event.target === lightbox) lightbox.close();
  });

  // 1-Click Copy Beginner Agent Prompt
  const copyPromptBtn = $('#copy-agent-prompt');
  const copyPromptLabel = $('#copy-agent-label');
  const promptTextEl = $('#agent-prompt-text');
  let promptTimer;
  copyPromptBtn?.addEventListener('click', async () => {
    const raw = promptTextEl?.textContent?.trim() || '';
    if (!raw) return;
    clearTimeout(promptTimer);
    try {
      await navigator.clipboard.writeText(raw);
      if (copyPromptLabel) copyPromptLabel.textContent = '已复制配置词 · 可直接发给 Agent';
      copyPromptBtn.classList.add('is-copied');
    } catch {
      if (promptTextEl) {
        const range = document.createRange();
        range.selectNodeContents(promptTextEl);
        getSelection().removeAllRanges();
        getSelection().addRange(range);
      }
      if (copyPromptLabel) copyPromptLabel.textContent = '已选中文字 · 请按 Cmd/Ctrl+C 复制';
    }
    promptTimer = setTimeout(() => {
      if (copyPromptLabel) copyPromptLabel.textContent = '一键复制 4 行配置词';
      copyPromptBtn.classList.remove('is-copied');
    }, 2800);
  });

  const modes = {
    daily: ['SYSTEM PROXY', '常用访问，轻量即开即用。', '适合浏览器、桌面客户端和跟随系统代理的应用。开启系统代理并保留国内外智能分流，免管理员密码授权。', '系统代理', ['系统代理开启，TUN 虚拟网卡关闭', '60,000+ 国内域名与网银自动走本地宽带', '点开 AI 护航可一键原子晋升深度代理']],
    deep: ['NATIVE TUN MODE', '全机接管，双向同步零死 DNS。', '适合终端命令行与桌面 AI 应用。采用定制 mihomo 原生 SCDynamicStore 动态 DNS 与原子交接，状态与「工具 → 网络 → 虚拟网卡」实时同步。', 'TUN 接管', ['utun / Wintun 虚拟网卡开启，退出零 DNS 残留', '日常切往深度取消授权可自动无损回退', '全机接管后依然严格执行国内外与四路分流']],
  };
  tabs('[data-mode]', button => {
    const key = button.dataset.mode;
    const [kicker, title, description, entry, points] = modes[key];
    $('#mode-kicker').textContent = kicker;
    $('#mode-title').textContent = title;
    $('#mode-description').textContent = description;
    $('#route-entry-label').textContent = entry;
    $('#mode-points').innerHTML = points.map(point => `<li><i data-lucide="check"></i>${point}</li>`).join('');
    $('.routing-preview').dataset.modeVisual = key;
    $('#mode-panel').setAttribute('aria-labelledby', button.id);
    icons();
  });

  const scenes = {
    ai: ['物理隔离 :27890 专口，支持独享家宽两跳与自动断网保护。', '将浏览器登录鉴权域与受护 CLI 统一钉死在同一纯净海外节点或「日常梯子 → 独享静态家宽」两跳链路；支持双向开关的自动断网保护与四层遥测静默（不含模型或账号服务）。'],
    streaming: ['7 大流媒体精确选区，未开总网也能一键联动。', '精确覆盖 Netflix、YouTube、Disney+、Spotify 等 7 套规则集，单独指定解锁地区而不改动主办公出口；未连总代理时点击会自动顺带拉起日常代理。'],
    direct: ['全天挂着代理不折腾，微信与网银直走本地宽带。', '置顶 60,000+ 国内权威域名白名单（Geosite-CN），收发大文件、刷国内视频与登录网银毫秒级直连，消除频繁开关代理的麻烦与银行异地风控。'],
  };
  tabs('[data-scene]', button => {
    const key = button.dataset.scene;
    $('#scene-title').textContent = scenes[key][0];
    $('#scene-description').textContent = scenes[key][1];
    $('#scene-panel').setAttribute('aria-labelledby', button.id);
    all('[data-branch]').forEach(branch => branch.classList.toggle('is-active', branch.dataset.branch === key));
  });

  let policy = 'auto';
  let generation = 0;
  let timer;
  function resetHandoff() {
    generation++;
    clearTimeout(timer);
    $('#primary-line')?.classList.remove('is-failed');
    $('#backup-line')?.classList.remove('is-chosen');
    if (!$('#primary-state')) return;
    $('#primary-state').textContent = '使用中';
    $('#backup-state').textContent = '待验证';
    $('#simulate-failure').disabled = false;
    $('#handoff-message').textContent = policy === 'auto'
      ? '自动模式会先验证候选；只有切换确认成功，才记录成功结果。'
      : '手动锁定保留你的选择。线路异常时提醒，不自动替换。';
  }
  all('[data-policy]').forEach(button => button.addEventListener('click', () => {
    policy = button.dataset.policy;
    all('[data-policy]').forEach(item => {
      item.classList.toggle('is-active', item === button);
      item.setAttribute('aria-pressed', String(item === button));
    });
    resetHandoff();
  }));
  $('#reset-failure')?.addEventListener('click', resetHandoff);
  $('#simulate-failure')?.addEventListener('click', () => {
    const current = ++generation;
    $('#primary-line').classList.add('is-failed');
    $('#primary-state').textContent = '连接异常';
    if (policy === 'manual') {
      $('#handoff-message').textContent = '已提醒线路异常。手动锁定保持不变，由你决定是否更换。';
      return;
    }
    $('#simulate-failure').disabled = true;
    $('#backup-state').textContent = '验证中';
    $('#handoff-message').textContent = '正在验证同国家候选的可用性……';
    timer = setTimeout(() => {
      if (current !== generation) return;
      $('#backup-line').classList.add('is-chosen');
      $('#backup-state').textContent = '已接替';
      $('#handoff-message').textContent = '候选验证通过，已确认接替。主线路之后恢复，也只提醒，不自动切回。';
      $('#simulate-failure').disabled = false;
    }, matchMedia('(prefers-reduced-motion: reduce)').matches ? 0 : 1400);
  });

  const proxyMarkup = $('#app-view')?.innerHTML;
  const views = {
    aishield: '<div class="app-view-head"><div><span class="small-label">AI SHIELD · :27890</span><h3>四大核心板块，状态实时在线。</h3></div><span class="app-mode-label">净度 A+ · 98分</span></div><div class="app-group-header"><span>四大防线状态</span><span>内存核验示意</span></div><div class="app-data-list"><div><i data-lucide="lock"></i><b>127.0.0.1:27890 专线（支持家宽两跳）</b><small>自动断网保护已开</small></div><div><i data-lucide="check-circle-2"></i><b>6 大核心域出口与双栈环境检测</b><small>6 / 6 一致</small></div><div><i data-lucide="eye-off"></i><b>Claude / Cursor 四层隐私遥测静默</b><small>SHA-256 已备份</small></div></div><p class="app-footnote">示意数据。各项保护均支持独立开关，真实检测在本地内存完成，绝不落盘明文 IP。</p>',
    profiles: '<div class="app-view-head"><div><span class="small-label">PROFILES</span><h3>自己的配置，集中管理。</h3></div></div><div class="app-group-header"><span>订阅与配置</span><span>示意数据</span></div><div class="app-data-list"><div><i data-lucide="link"></i><b>我的订阅</b><small>沙盒安全校验 · 余量同步</small></div><div><i data-lucide="file-text"></i><b>独享家宽与本地配置</b><small>支持两跳串联</small></div></div><p class="app-footnote">支持远程订阅、静态家宽连接串与本地配置。更新频率、节点和规则由你的配置决定。</p>',
    connections: '<div class="app-view-head"><div><span class="small-label">CONNECTIONS</span><h3>看清每一次访问去向。</h3></div></div><div class="app-group-header"><span>请求与匹配策略</span><span>示意数据</span></div><div class="app-data-list"><div><i data-lucide="shield"></i><b>AI 服务请求 (:27890)</b><small>Mclash-AI-Ingress</small></div><div><i data-lucide="play"></i><b>流媒体请求</b><small>Mclash-Streaming</small></div><div><i data-lucide="house"></i><b>国内网银与微信请求</b><small>DIRECT</small></div></div><p class="app-footnote">实际连接页展示运行中的连接信息。这里不读取你的网络活动。</p>',
  };
  let selectedProxy = '日本线路';
  function updateProxySelection() {
    all('[data-proxy]').forEach(row => {
      const selected = row.dataset.proxy === selectedProxy;
      row.classList.toggle('is-selected', selected);
      row.setAttribute('aria-pressed', String(selected));
      row.querySelector('small').textContent = selected ? '已选中' : '备用选择';
      row.querySelector('svg, i')?.remove();
      const icon = document.createElement('i');
      icon.dataset.lucide = selected ? 'circle-check' : 'circle';
      row.append(icon);
    });
    icons();
  }
  all('[data-view]').forEach(button => {
    button.title = button.textContent.trim();
    button.setAttribute('aria-label', button.textContent.trim());
    button.addEventListener('click', () => {
      all('[data-view]').forEach(item => {
        item.classList.toggle('is-active', item === button);
        item.setAttribute('aria-pressed', String(item === button));
      });
      $('#app-view').innerHTML = button.dataset.view === 'proxies' ? proxyMarkup : views[button.dataset.view];
      if (button.dataset.view === 'proxies') updateProxySelection();
      icons();
    });
  });
  $('#app-view')?.addEventListener('click', event => {
    const button = event.target.closest('[data-proxy]');
    if (!button) return;
    selectedProxy = button.dataset.proxy;
    updateProxySelection();
  });

  // Subpage sticky document-nav scroll-spy
  const docNavLinks = all('.document-nav a[href^="#"]');
  if (docNavLinks.length && 'IntersectionObserver' in window) {
    const sections = docNavLinks.map(link => $(link.getAttribute('href'))).filter(Boolean);
    const setActive = id => docNavLinks.forEach(link => link.classList.toggle('is-active', link.getAttribute('href') === `#${id}`));
    if (sections[0]) setActive(sections[0].id);
    const spy = new IntersectionObserver(entries => {
      const hit = entries.filter(e => e.isIntersecting).sort((a, b) => a.boundingClientRect.top - b.boundingClientRect.top)[0];
      if (hit) setActive(hit.target.id);
    }, { rootMargin: '-18% 0px -68% 0px' });
    sections.forEach(section => spy.observe(section));
  }

  // Auto-promote Windows x64 or Intel Mac CTA buttons based on visitor OS/arch
  (async () => {
    const headerBtn = $('.header-download[data-href-x64]');
    const ua = `${navigator.platform || ''} ${navigator.userAgent || ''}`;
    const isMobileUa = /iPhone|iPad|iPod|Android/i.test(ua);
    if (isMobileUa) return;

    const isWindows = /\b(?:Windows|Win64|Win32|WOW64)\b/i.test(ua);
    if (isWindows) {
      if (headerBtn && headerBtn.dataset.hrefWin) {
        headerBtn.href = headerBtn.dataset.hrefWin;
        headerBtn.dataset.download = 'win-x64';
        const label = headerBtn.querySelector('span');
        if (label) label.textContent = '下载 Windows 版';
      }
      all('[data-download="win-x64"]').forEach(winBtn => {
        const pair = winBtn.closest('.download-pair, .hero-download-pair');
        if (!pair) return;
        const armBtn = pair.querySelector('[data-download="arm64"]');
        if (winBtn.classList.contains('button-outline')) {
          winBtn.classList.remove('button-outline');
          if (armBtn) armBtn.classList.add('button-outline');
        } else if (winBtn.classList.contains('button-dark-outline')) {
          winBtn.classList.remove('button-dark-outline');
          winBtn.classList.add('button-light');
          if (armBtn) {
            armBtn.classList.remove('button-light');
            armBtn.classList.add('button-dark-outline');
          }
        }
        pair.prepend(winBtn);
      });
      return;
    }

    if (!headerBtn || !/\bMac(?:intosh|Intel|PPC|_PowerPC)\b/i.test(ua)) return;
    let archState = 'unknown';
    try {
      if (navigator.userAgentData?.getHighEntropyValues) {
        const info = await navigator.userAgentData.getHighEntropyValues(['architecture']);
        archState = info.architecture === 'x86' ? 'x64' : 'arm64';
      } else {
        const canvas = document.createElement('canvas');
        const gl = canvas.getContext('webgl') || canvas.getContext('experimental-webgl');
        if (gl) {
          const dbg = gl.getExtension('WEBGL_debug_renderer_info');
          const renderer = dbg ? String(gl.getParameter(dbg.UNMASKED_RENDERER_WEBGL)) : '';
          gl.getExtension('WEBGL_lose_context')?.loseContext();
          if (/(Intel|AMD|Radeon)/i.test(renderer) && !/Apple M/i.test(renderer)) {
            archState = 'x64';
          } else if (/Apple M\d/i.test(renderer)) {
            archState = 'arm64';
          } else {
            archState = 'ambiguous';
          }
        }
      }
    } catch {}
    if (archState === 'x64') {
      headerBtn.href = headerBtn.dataset.hrefX64;
      headerBtn.dataset.download = 'x64';
      const label = headerBtn.querySelector('span');
      if (label) label.textContent = '下载 Intel 版';
    } else if (archState === 'ambiguous') {
      headerBtn.href = $('#download')
        ? '#download'
        : ($('#install') ? '#install' : ($('#release') ? '#release' : '/#download'));
      headerBtn.removeAttribute('download');
      const label = headerBtn.querySelector('span');
      if (label) label.textContent = '选择芯片版本';
    }
  })();

  all('.copy-hash').forEach(button => button.addEventListener('click', async () => {
    const checksumRoot = button.closest('.checksum');
    const status = checksumRoot?.querySelector('.copy-status');
    try {
      await navigator.clipboard.writeText(button.dataset.hash);
      if (status) status.textContent = '已复制 SHA-256';
    } catch {
      const codeEl =
        button.closest('.checksum-item')?.querySelector('code') ||
        checksumRoot?.querySelector('code');
      if (codeEl) {
        const range = document.createRange();
        range.selectNodeContents(codeEl);
        getSelection().removeAllRanges();
        getSelection().addRange(range);
      }
      if (status) status.textContent = '已选中校验值，可手动复制';
    }
  }));
  const forceInstantReveal =
    matchMedia('(prefers-reduced-motion: reduce)').matches ||
    navigator.webdriver ||
    location.search.includes('qa_reveal=1');
  if ('IntersectionObserver' in window && !forceInstantReveal) {
    const revealEl = (el) => {
      el.classList.add('is-revealed');
      el.classList.remove('will-reveal');
    };
    const observer = new IntersectionObserver(entries => entries.forEach(entry => {
      if (!entry.isIntersecting) return;
      revealEl(entry.target);
      observer.unobserve(entry.target);
    }), { threshold: 0.01, rootMargin: '0px 0px 180px 0px' });
    all('[data-reveal]').forEach(element => {
      const rect = element.getBoundingClientRect();
      if (rect.top <= window.innerHeight * 1.08) {
        revealEl(element);
      } else {
        element.classList.add('will-reveal');
        observer.observe(element);
      }
    });
    const sweepVisible = () => {
      all('[data-reveal].will-reveal').forEach(el => {
        if (el.getBoundingClientRect().top <= window.innerHeight * 1.15) {
          revealEl(el);
          observer.unobserve(el);
        }
      });
    };
    window.addEventListener('scroll', sweepVisible, { passive: true });
    window.addEventListener('hashchange', () => setTimeout(sweepVisible, 60));
  }
})();
