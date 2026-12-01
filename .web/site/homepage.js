(() => {
  const header = document.querySelector('[data-header]');
  const bar = header.querySelector('.site-nav');
  const menuButton = header.querySelector('[data-menu-button]');
  const nav = header.querySelector('.site-links');
  const indicator = nav.querySelector('.nav-indicator');
  const glass = header.querySelector('.nav-glass');
  const desktop = window.matchMedia('(min-width: 981px)');
  const reduced = window.matchMedia('(prefers-reduced-motion: reduce)');
  const transparency = window.matchMedia('(prefers-reduced-transparency: reduce)');
  const sections = [...nav.querySelectorAll('a[href^="#"]')].map((link) => ({
    link,
    section: document.querySelector(link.hash),
  }));
  let activeLink = sections[0].link;
  let pendingScroll = false;
  let mapAspect = 0;

  function positionIndicator(link, animate = true) {
    if (!desktop.matches) return;
    const position = { x: link.offsetLeft, width: link.offsetWidth };
    if (window.gsap) {
      window.gsap.killTweensOf(indicator);
      if (animate && !reduced.matches) {
        window.gsap.to(indicator, { ...position, duration: .34, ease: 'power3.out' });
        return;
      }
    }
    indicator.style.transform = 'translateX(' + position.x + 'px)';
    indicator.style.width = position.width + 'px';
  }

  function syncScroll() {
    pendingScroll = false;
    const threshold = header.getBoundingClientRect().bottom + 30;
    let next = sections[0].link;
    for (const { link, section } of sections) {
      if (section.getBoundingClientRect().top <= threshold) next = link;
    }
    if (next === activeLink) return;
    activeLink.removeAttribute('aria-current');
    next.setAttribute('aria-current', 'location');
    activeLink = next;
    if (!nav.matches(':hover')) positionIndicator(activeLink);
  }

  function setMenu(open, returnFocus = false) {
    header.classList.toggle('menu-active', open);
    nav.inert = !desktop.matches && !open;
    menuButton.setAttribute('aria-expanded', String(open));
    menuButton.setAttribute('aria-label', open ? '关闭菜单' : '打开菜单');
    if (open) activeLink.focus({ preventScroll: true });
    else if (returnFocus) menuButton.focus();
  }

  function updateRefraction() {
    if (transparency.matches || !CSS.supports('backdrop-filter', 'url("#nav-refraction")')) {
      header.classList.remove('has-refraction');
      return;
    }

    const aspect = bar.clientWidth / bar.clientHeight;
    if (Math.abs(aspect - mapAspect) > .08) {
      const canvas = document.createElement('canvas');
      const height = 64;
      const width = Math.max(height, Math.round(height * aspect));
      canvas.width = width;
      canvas.height = height;
      const ctx = canvas.getContext('2d');
      if (!ctx) return;
      const pixels = ctx.createImageData(width, height);
      const radius = height / 2;
      const bevel = 13;
      for (let y = 0; y < height; y++) {
        for (let x = 0; x < width; x++) {
          const dx = x + .5 - Math.max(radius, Math.min(width - radius, x + .5));
          const dy = y + .5 - radius;
          const distance = Math.hypot(dx, dy);
          const edge = (radius - distance) / bevel;
          const strength = edge >= 0 && edge < 1 ? 92 * Math.sin(Math.PI * edge) : 0;
          const index = (y * width + x) * 4;
          pixels.data[index] = 128 - strength * dx / (distance || 1);
          pixels.data[index + 1] = 128 - strength * dy / (distance || 1);
          pixels.data[index + 2] = 128;
          pixels.data[index + 3] = 255;
        }
      }
      ctx.putImageData(pixels, 0, 0);
      document.querySelector('[data-glass-map]').setAttribute('href', canvas.toDataURL());
      mapAspect = aspect;
    }
    header.classList.add('has-refraction');
  }

  menuButton.addEventListener('click', () => setMenu(!header.classList.contains('menu-active'), true));
  window.addEventListener('scroll', () => {
    if (!pendingScroll) requestAnimationFrame(syncScroll);
    pendingScroll = true;
  }, { passive: true });
  desktop.addEventListener('change', () => setMenu(false));
  transparency.addEventListener('change', updateRefraction);
  nav.addEventListener('click', (event) => {
    const link = event.target.closest('a');
    if (!link || desktop.matches || event.metaKey || event.ctrlKey || event.altKey || event.shiftKey) return;
    const target = sections.find((item) => item.link === link)?.section;
    setMenu(false, !target);
    if (target) {
      const heading = target.querySelector('h2, h1') || target;
      heading.setAttribute('tabindex', '-1');
      requestAnimationFrame(() => {
        if (window.location.hash === link.hash) heading.focus({ preventScroll: true });
      });
    }
  });
  nav.addEventListener('pointerover', (event) => {
    const link = event.target.closest('a');
    if (link && event.pointerType !== 'touch') positionIndicator(link);
  });
  nav.addEventListener('pointerleave', () => positionIndicator(activeLink));
  bar.addEventListener('pointermove', (event) => {
    if (event.pointerType === 'touch' || reduced.matches || transparency.matches) return;
    const bounds = bar.getBoundingClientRect();
    glass.style.setProperty('--glass-x', (event.clientX - bounds.left) + 'px');
    glass.style.setProperty('--glass-y', (event.clientY - bounds.top) + 'px');
  });
  document.addEventListener('pointerdown', (event) => {
    if (!header.contains(event.target) && header.classList.contains('menu-active')) {
      setMenu(false, nav.contains(document.activeElement));
    }
  });
  document.addEventListener('focusin', (event) => {
    if (!header.contains(event.target) && header.classList.contains('menu-active')) setMenu(false);
  });
  document.addEventListener('keydown', (event) => {
    if (event.key === 'Escape' && header.classList.contains('menu-active')) setMenu(false, true);
  });

  setMenu(false);
  syncScroll();
  new ResizeObserver(() => {
    positionIndicator(activeLink, false);
    updateRefraction();
    syncScroll();
  }).observe(bar);
})();

;
(() => {
  const demo = document.querySelector('#demo');
  const desktop = demo.querySelector('[data-panel="desktop"]');
  const phone = demo.querySelector('[data-panel="client"]');
  const status = demo.querySelector('.demo-status');
  const dialog = demo.querySelector('.demo-dialog');
  const dialogTitle = dialog.querySelector('h2');
  const dialogImage = dialog.querySelector('.demo-dialog-image');
  const dismiss = dialog.querySelector('[data-dismiss]');
  const chat = dialog.querySelector('.demo-chat');
  const chatInput = chat.querySelector('input');
  const chatOutput = chat.querySelector('.demo-chat-output');
  const file = dialog.querySelector('.demo-file');

  const pages = {
    host: { overview: '概览', agents: 'Agent 状态', connection: '连接信息', settings: '设置' },
    relay: { overview: '概览', access: '接入状态', connection: '连接信息', settings: '设置' },
    client: { session: '会话', files: '文件', connection: '连接' },
  };
  const names = { host: '主机', relay: '中继', client: '移动客户端' };
  const selected = { host: 'overview', relay: 'overview', client: 'session' };
  const online = { host: true, relay: true };
  let toolsOpen = false;
  let dialogOpener;

  function srcFor(device, state) {
    return './assets/' + device + '-' + state + '.webp';
  }

  function button(label, run) {
    const control = document.createElement('button');
    control.type = 'button';
    control.textContent = label;
    control.addEventListener('click', run);
    return control;
  }

  function hotspot(label, box, key, run) {
    const control = button('', run);
    control.className = 'demo-hotspot';
    control.title = label;
    control.setAttribute('aria-label', label);
    control.dataset.key = key;
    ['--x', '--y', '--w', '--h'].forEach((name, index) => {
      control.style.setProperty(name, box[index] + '%');
    });
    return control;
  }

  function updateScreen(panel, device, animate = true) {
    const current = selected[device];
    const isPhone = device === 'client';
    const img = panel.querySelector('img');
    const overlay = panel.querySelector('.demo-hotspots');
    const focusedKey = overlay.contains(document.activeElement) ? document.activeElement.dataset.key : '';
    const slide = isPhone && current === 'session' && toolsOpen ? 'session-tools'
      : !isPhone && current === 'overview' && !online[device] ? 'stopped'
      : current;
    const nextSrc = srcFor(device, slide);
    img.alt = 'RemoteAISync ' + names[device] + ' · ' + pages[device][current]
      + (slide === 'stopped' ? '（服务已停止）' : slide === 'session-tools' ? '（工具面板）' : '');
    if (img.getAttribute('src') !== nextSrc) {
      img.src = nextSrc;
      if (animate) panel.dispatchEvent(new CustomEvent('ras:screen', { bubbles: true }));
    }

    const choose = (page) => {
      if (selected[device] === page && !(isPhone && toolsOpen)) return;
      selected[device] = page;
      if (isPhone) toolsOpen = false;
      updateScreen(panel, device);
    };
    const navigation = Object.entries(pages[device]);
    const targets = navigation.map(([page, title], index) => {
      const box = isPhone ? [4 + index * 31, 81.7, 30, 6]
        : [1.1, 21.3 + index * 6.1, 15.7, 5.9];
      return hotspot('打开' + names[device] + title, box, page, () => choose(page));
    });
    if (isPhone) {
      addPhoneTargets(targets, current);
    } else {
      targets.push(
        hotspot('切换到主机控制台', [1.1, 13.4, 7.6, 5.9], 'host', () => chooseDevice('host')),
        hotspot('切换到中继控制台', [8.8, 13.4, 8.2, 5.9], 'relay', () => chooseDevice('relay')),
      );
      if (current === 'overview') {
        const toggle = online[device] ? '停止' : '启动';
        const box = online[device] ? [42.8, 40, 6.6, 8.5] : [49.7, 40, 7.3, 8.5];
        targets.push(hotspot(toggle + names[device] + '演示服务', box, 'service', () => {
          online[device] = !online[device];
          status.textContent = names[device] + '演示服务已' + toggle;
          updateScreen(panel, device);
        }));
        if (online[device]) {
          targets.push(hotspot('重启' + names[device] + '演示服务', [50, 40, 7, 8.5], 'restart', () => {
            panel.dispatchEvent(new CustomEvent('ras:screen', { bubbles: true }));
            status.textContent = names[device] + '演示服务已重启';
          }));
        }
      }
    }
    overlay.replaceChildren(...targets);
    if (focusedKey) targets.find((control) => control.dataset.key === focusedKey)?.focus({ preventScroll: true });
  }

  function addPhoneTargets(targets, page) {
    if (page === 'session') {
      targets.push(hotspot('切换会话工具面板', [4, 73.7, 92, 4.4], 'tools', () => {
        toolsOpen = !toolsOpen;
        updateScreen(phone, 'client');
      }));
      targets.push(hotspot('撰写演示消息', [4, 78.3, 92, 5.2], 'compose', () => {
        showDialog('会话演示', chat);
        chatInput.focus();
      }));
    }
    if (page === 'files') {
      targets.push(hotspot('预览示例目录 .agents', [4, 45.8, 92, 5.5], 'preview', () => {
        file.textContent = '.agents/\n└── skills/';
        showDialog('.agents · 示例目录', file);
      }));
    }
  }

  function chooseDevice(device) {
    if (device === 'client' || demo.dataset.device === device) return;
    demo.dataset.device = device;
    updateScreen(desktop, device);
  }

  function showDialog(title, content) {
    dialogOpener = document.activeElement;
    dialogTitle.textContent = title;
    for (const element of [dialogImage, chat, file]) element.hidden = element !== content;
    dialog.showModal();
    dismiss.focus();
    dialog.dispatchEvent(new CustomEvent('ras:dialog', { bubbles: true }));
  }

  function showImage(image) {
    dialogImage.src = image.src;
    dialogImage.alt = image.alt;
    showDialog(image.alt, dialogImage);
  }

  demo.addEventListener('ras:preview-image', ({ detail }) => showImage(detail));
  demo.addEventListener('ras:show-view', ({ detail }) => {
    const { device, page } = detail;
    if (!pages[device]?.[page]) return;
    selected[device] = page;
    if (device === 'client') toolsOpen = false;
    if (device === 'client') {
      toolsOpen = false;
      updateScreen(phone, device);
    } else if (demo.dataset.device === device) updateScreen(desktop, device);
    else chooseDevice(device);
  });
  dismiss.addEventListener('click', () => dialog.close());
  dialog.addEventListener('click', (event) => {
    if (event.target === dialog) dialog.close();
  });
  dialog.addEventListener('close', () => dialogOpener?.focus({ preventScroll: true }));
  chat.addEventListener('submit', (event) => {
    event.preventDefault();
    const message = chatInput.value.trim();
    if (!message) return;
    chatOutput.textContent = '你：' + message + '\nAgent：这是本地演示回复。真实会话可通过 Web App 连接主机。';
    chatInput.value = '';
  });
  updateScreen(desktop, 'host', false);
  updateScreen(phone, 'client', false);
})();

;
(() => {
  const featureGrid = document.querySelector('.ras-feature-grid');
  const demo = document.querySelector('#demo');

  for (const button of featureGrid.querySelectorAll('.ras-feature-enlarge')) button.hidden = false;

  featureGrid.addEventListener('click', (event) => {
    const enlarge = event.target.closest('.ras-feature-enlarge');
    if (enlarge) {
      const screenshot = enlarge.closest('.ras-feature').querySelector('.ras-feature-image');
      demo.dispatchEvent(new CustomEvent('ras:preview-image', { detail: screenshot }));
      return;
    }

    const link = event.target.closest('[data-demo-view]');
    if (!link || event.metaKey || event.ctrlKey || event.altKey || event.shiftKey) return;
    const [device, page] = link.dataset.demoView.split('/');
    demo.dispatchEvent(new CustomEvent('ras:show-view', { detail: { device, page } }));
    demo.setAttribute('tabindex', '-1');
    requestAnimationFrame(() => {
      if (window.location.hash === '#demo') demo.focus({ preventScroll: true });
    });
  });
})();

;
(() => {
  const gsap = window.gsap;
  if (!gsap) return;

  const media = gsap.matchMedia();
  const ScrollTrigger = window.ScrollTrigger;
  if (ScrollTrigger) {
    gsap.registerPlugin(ScrollTrigger);
    media.add('(prefers-reduced-motion: no-preference) and (min-width: 701px) and (min-height: 600px)', () => {
      const stage = document.querySelector('.ras-macbook');
      const lid = stage.querySelector('.ras-macbook-lid');
      gsap.timeline({
        defaults: { ease: 'none' },
        scrollTrigger: { trigger: stage, start: 'top 94%', end: 'top 28%', scrub: .32 },
      })
        .fromTo(lid, { '--lid-angle': '-88deg' }, { '--lid-angle': '-9deg', ease: 'power1.inOut' }, 0)
        .fromTo(stage, { '--screen-light': .15 }, { '--screen-light': .85 }, .08);
    });
  }

  media.add('(prefers-reduced-motion: no-preference) and (hover: hover) and (pointer: fine)', () => {
    const listeners = [...document.querySelectorAll('.ras-feature')].map((card) => {
      const layer = card.querySelector('.ras-feature-layer');
      const image = card.querySelector('.ras-feature-image, .ras-feature-source');
      const moveX = gsap.quickTo(layer, 'x', { duration: .44, ease: 'power3.out' });
      const moveY = gsap.quickTo(layer, 'y', { duration: .44, ease: 'power3.out' });
      const scale = gsap.quickTo(layer, 'scale', { duration: .48, ease: 'power3.out' });
      const driftX = gsap.quickTo(image, 'x', { duration: .56, ease: 'power3.out' });
      const driftY = gsap.quickTo(image, 'y', { duration: .56, ease: 'power3.out' });
      const wobble = (event) => {
        if (event.pointerType === 'touch') return;
        const bounds = card.getBoundingClientRect();
        const x = (event.clientX - bounds.left) / bounds.width - .5;
        const y = (event.clientY - bounds.top) / bounds.height - .5;
        moveX(x * 10);
        moveY(y * 10);
        scale(1.012);
        driftX(x * -24);
        driftY(y * -20);
      };
      const reset = () => {
        moveX(0);
        moveY(0);
        scale(1);
        driftX(0);
        driftY(0);
      };
      card.addEventListener('pointermove', wobble);
      card.addEventListener('pointerleave', reset);
      return () => {
        card.removeEventListener('pointermove', wobble);
        card.removeEventListener('pointerleave', reset);
      };
    });
    return () => listeners.forEach((remove) => remove());
  });

  media.add('(prefers-reduced-motion: no-preference)', (context) => {
    const heroCopy = Array.from(document.querySelector('.hero-copy').children);
    const heroPanels = '.demo-toolbar, .demo-device';
    const ease = 'power3.out';
    const entry = gsap.timeline({ defaults: { ease, clearProps: 'opacity,transform' } });
    entry
      .from(heroCopy, { opacity: .35, y: 14, duration: .52, stagger: .045 })
      .from(heroPanels, { opacity: .35, y: 16, duration: .65, stagger: .075 }, .1);

    const play = (target, vars) => {
      gsap.killTweensOf(target);
      context.add(() => gsap.fromTo(target, vars, {
        opacity: 1, x: 0, y: 0, scale: 1, scaleX: 1, duration: .3,
        ease, overwrite: 'auto', clearProps: 'opacity,transform,transformOrigin',
      }));
    };
    const onScreen = ({ target }) => {
      play(target.querySelector('.demo-screen > img'), { opacity: .5 });
    };
    const onDialog = ({ target }) => play(target, { opacity: .35, y: 10, scale: .99 });
    const nativeFaqMotion = CSS.supports('selector(::details-content)') && CSS.supports('interpolate-size', 'allow-keywords');
    const faq = [...document.querySelectorAll('.ras-faq-list details')];
    const openTargets = new WeakMap();
    const onFaqClick = (event) => {
      event.preventDefault();
      const item = event.currentTarget.parentElement;
      const answer = item.querySelector('p');
      const shouldOpen = !(openTargets.get(item) ?? item.open);
      const height = item.open ? answer.getBoundingClientRect().height : 0;
      openTargets.set(item, shouldOpen);
      context.add(() => {
        gsap.killTweensOf(answer);
        if (shouldOpen) item.open = true;
        gsap.fromTo(answer, { height, overflow: 'hidden', paddingBottom: 0 }, {
          height: shouldOpen ? 'auto' : 0,
          paddingBottom: shouldOpen ? 18 : 0,
          duration: .32,
          ease,
          onComplete: () => {
            item.open = shouldOpen;
            gsap.set(answer, { clearProps: 'height,paddingBottom,overflow' });
          },
        });
      });
    };

    document.addEventListener('ras:screen', onScreen);
    document.addEventListener('ras:dialog', onDialog);
    if (!nativeFaqMotion) faq.forEach((item) => item.querySelector('summary').addEventListener('click', onFaqClick));
    return () => {
      document.removeEventListener('ras:screen', onScreen);
      document.removeEventListener('ras:dialog', onDialog);
      if (!nativeFaqMotion) {
        faq.forEach((item) => {
          item.querySelector('summary').removeEventListener('click', onFaqClick);
          item.open = openTargets.get(item) ?? item.open;
        });
      }
    };
  });
})();

;
(() => {
  const gsap = window.gsap;
  const ScrollTrigger = window.ScrollTrigger;
  if (!gsap || !ScrollTrigger) return;

  gsap.registerPlugin(ScrollTrigger);

  const header = document.querySelector('.site-header');
  const stories = [...document.querySelectorAll('[data-story]')];
  const media = gsap.matchMedia();

  for (const section of stories) {
    const stage = section.querySelector('.ras-story-stage');
    const scenes = [...section.querySelectorAll('.ras-story-scene')];
    const indexLabel = section.querySelector('.ras-story-index');
    const progressFills = [...section.querySelectorAll('.ras-story-progress-bars i')];

    media.add('(prefers-reduced-motion: no-preference) and (min-height: 600px)', () => {
      section.dataset.scrollEnhanced = '';

      const updateProgress = (progress) => {
        const position = Math.min(progress * scenes.length, scenes.length - 0.001);
        const activeIndex = Math.floor(position);
        indexLabel.textContent = String(activeIndex + 1).padStart(2, '0') + ' / ' + String(scenes.length).padStart(2, '0');
        scenes.forEach((scene, index) => scene.setAttribute('aria-hidden', String(index !== activeIndex)));
        progressFills.forEach((fill, index) => {
          gsap.set(fill, { scaleX: gsap.utils.clamp(0, 1, position - index) });
        });
      };

      scenes.forEach((scene, index) => {
        scene.setAttribute('aria-hidden', String(index !== 0));
        gsap.set(scene, { autoAlpha: index === 0 ? 1 : 0, y: index === 0 ? 0 : 16, scale: index === 0 ? 1 : .985 });
      });

      const timeline = gsap.timeline({
        scrollTrigger: {
          trigger: section,
          start: () => 'top top+=' + Math.round(header.getBoundingClientRect().bottom + 14),
          end: () => '+=' + Math.round(window.innerHeight * 2),
          pin: stage,
          pinSpacing: true,
          scrub: .42,
          invalidateOnRefresh: true,
          onUpdate: (self) => updateProgress(self.progress),
          onRefresh: (self) => updateProgress(self.progress),
        },
      });

      scenes.forEach((scene, index) => {
        const sceneStart = index;
        const copy = scene.querySelector('.ras-story-copy');
        const art = scene.querySelector('.ras-story-art');

        if (index === 0) {
          timeline.fromTo(copy, { autoAlpha: .3, y: 16 }, { autoAlpha: 1, y: 0, duration: .34, ease: 'power2.out' }, 0);
          timeline.fromTo(art, { autoAlpha: .25, x: 24, scale: .98 }, { autoAlpha: 1, x: 0, scale: 1, duration: .42, ease: 'power2.out' }, .04);
        } else {
          const transition = sceneStart - .1;
          const previous = scenes[index - 1];
          timeline.to(previous, { autoAlpha: 0, y: -12, scale: .99, duration: .2, ease: 'power1.inOut' }, transition);
          timeline.fromTo(scene, { autoAlpha: 0, y: 16, scale: .985 }, { autoAlpha: 1, y: 0, scale: 1, duration: .2, ease: 'power2.out' }, transition);
          timeline.fromTo(copy, { autoAlpha: .25, y: 14 }, { autoAlpha: 1, y: 0, duration: .3, ease: 'power2.out' }, transition + .04);
          timeline.fromTo(art, { autoAlpha: .2, x: 22, scale: .98 }, { autoAlpha: 1, x: 0, scale: 1, duration: .4, ease: 'power2.out' }, transition + .06);
        }

        const signals = [...scene.querySelectorAll('.ras-topology-link b')];
        if (signals.length) {
          timeline.fromTo(signals, { x: -15, autoAlpha: .25 }, {
            x: 15,
            autoAlpha: 1,
            duration: .48,
            stagger: .13,
            ease: 'power1.inOut',
          }, sceneStart + .2);
        }

        const steps = [...scene.querySelectorAll('.ras-story-steps li')];
        if (steps.length) {
          timeline.fromTo(steps, { autoAlpha: .45, x: -10 }, {
            autoAlpha: 1,
            x: 0,
            duration: .28,
            stagger: .075,
            ease: 'power2.out',
          }, sceneStart + .16);
        }

        const screens = [...scene.querySelectorAll('.ras-story-screens img')];
        if (screens.length) {
          timeline.fromTo(screens, { y: 14, rotateZ: index === 2 ? 0 : -1.5, autoAlpha: .65 }, {
            y: 0,
            rotateZ: 0,
            autoAlpha: 1,
            duration: .34,
            stagger: .1,
            ease: 'power2.out',
          }, sceneStart + .12);
        }
      });

      timeline.to({}, { duration: 1 }, 2);
      updateProgress(0);
      requestAnimationFrame(() => ScrollTrigger.refresh());

      return () => {
        section.removeAttribute('data-scroll-enhanced');
        scenes.forEach((scene) => {
          scene.removeAttribute('aria-hidden');
          scene.classList.remove('is-active');
        });
        indexLabel.textContent = '01 / ' + String(scenes.length).padStart(2, '0');
        progressFills.forEach((fill) => gsap.set(fill, { clearProps: 'transform' }));
      };
    });
  }

  media.add('(prefers-reduced-motion: no-preference) and (hover: hover) and (pointer: fine)', () => {
    const cleanups = [];

    for (const section of stories) {
      for (const art of section.querySelectorAll('.ras-story-art')) {
        const tiltX = gsap.quickTo(art, 'rotationX', { duration: .42, ease: 'power3.out' });
        const tiltY = gsap.quickTo(art, 'rotationY', { duration: .42, ease: 'power3.out' });
        const onMove = (event) => {
          if (event.pointerType === 'touch') return;
          const bounds = art.getBoundingClientRect();
          tiltX(((event.clientY - bounds.top) / bounds.height - .5) * -3);
          tiltY(((event.clientX - bounds.left) / bounds.width - .5) * 3);
        };
        const onLeave = () => {
          tiltX(0);
          tiltY(0);
        };

        art.addEventListener('pointermove', onMove);
        art.addEventListener('pointerleave', onLeave);
        cleanups.push(() => {
          art.removeEventListener('pointermove', onMove);
          art.removeEventListener('pointerleave', onLeave);
          gsap.set(art, { rotationX: 0, rotationY: 0, clearProps: 'transform' });
        });
      }
    }

    return () => cleanups.forEach((cleanup) => cleanup());
  });
})();

;
(() => {
  const frame = document.querySelector('.ras-promo-frame');
  const video = frame.querySelector('video');
  const fullscreen = frame.querySelector('[data-promo-fullscreen]');
  const playbackError = frame.querySelector('.ras-promo-error');

  function updateButton(button, label, icon) {
    button.setAttribute('aria-label', label);
    button.title = label;
    button.querySelector('use').setAttribute('href', '#icon-' + icon);
  }

  function startPlayback() {
    video.play().catch(() => {});
  }

  function togglePlayback() {
    if (video.paused || video.ended) startPlayback();
    else video.pause();
  }

  video.addEventListener('click', togglePlayback);
  video.addEventListener('keydown', (event) => {
    if (event.code !== 'Space' && event.code !== 'Enter') return;
    event.preventDefault();
    togglePlayback();
  });
  video.addEventListener('error', () => {
    fullscreen.hidden = true;
    playbackError.hidden = false;
  });

  const standardFullscreen = document.fullscreenEnabled && typeof frame.requestFullscreen === 'function';
  if (standardFullscreen || typeof video.webkitEnterFullscreen === 'function') {
    fullscreen.hidden = false;
    fullscreen.addEventListener('click', () => {
      if (document.fullscreenElement === frame) {
        document.exitFullscreen().catch(() => {});
      } else if (standardFullscreen) {
        frame.requestFullscreen().catch(() => {});
      } else if (video.readyState > 0) {
        video.webkitEnterFullscreen();
      }
    });
    document.addEventListener('fullscreenchange', () => {
      updateButton(fullscreen, document.fullscreenElement === frame ? '退出全屏' : '全屏播放', 'maximize');
    });
  }

  video.controls = false;
  if (!('IntersectionObserver' in window)) return;

  const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
  const visibleRatio = .35;
  const observer = new IntersectionObserver(([entry]) => {
    if (entry.intersectionRatio < visibleRatio || reducedMotion.matches) return;

    observer.disconnect();
    startPlayback();
  }, { threshold: visibleRatio });

  video.addEventListener('play', () => observer.disconnect(), { once: true });
  observer.observe(video);
})();
