// Links remain readable without JavaScript. No video or extra slides load on arrival.
(() => {
  'use strict';
  const articles = [...document.querySelectorAll('.lesson')];
  const links = [...document.querySelectorAll('.rail nav a')];
  const chooser = document.querySelector('.chooser');
  const picker = chooser.querySelector('select');
  const dialog = document.querySelector('dialog');
  const stage = dialog.querySelector('.stage');
  const viewerName = dialog.querySelector('h2');
  const original = dialog.querySelector('.original');
  const compact = matchMedia('(max-width:760px)');
  const canShow = typeof dialog.showModal === 'function';
  const plainClick = e => !e.metaKey && !e.shiftKey && !e.ctrlKey && !e.altKey && e.button === 0;
  const current = () => articles.find(a => !a.hidden);
  const label = a => a.querySelector('.watch').dataset.device;

  function choose(initial = false) {
    if (dialog.open) dialog.close();
    const key = location.hash.slice(1);
    const selected = articles.find(a => a.id === key) || (key === 'devices' && current()) || articles[0];
    articles.forEach(a => { a.hidden = a !== selected; });
    for (const a of links) {
      if (a.hash === '#' + selected.id) a.setAttribute('aria-current', 'page');
      else a.removeAttribute('aria-current');
    }
    picker.value = selected.id;
    document.title = label(selected) + ' tutorial · Aether Omni';
    const image = selected.querySelector('.focus-photo img');
    image.loading = 'eager';
    if (!initial) {
      const focus = key === 'devices' ? (picker.clientWidth ? picker : document.querySelector('.rail [aria-current]'))
          : selected.querySelector('h2');
      focus.focus({preventScroll:true});
    }
    window.scrollTo({top:0,behavior:'instant'});
  }

  function showMedia(opener, title, element, caption = '') {
    // WebKit pointer clicks can leave focus on the device picker. Tell the
    // native dialog exactly which control should get focus when it closes.
    clearStage();
    opener.focus({preventScroll:true});
    viewerName.textContent = title;
    original.hidden = element.tagName === 'VIDEO';
    original.href = element.src;
    stage.replaceChildren(element);
    if (caption) {
      const p = document.createElement('p');
      p.textContent = caption;
      stage.append(p);
    }
    dialog.showModal();
    dialog.querySelector('.dismiss').focus({preventScroll:true});
  }

  dialog.querySelector('.dismiss').addEventListener('click', () => dialog.close());
  dialog.addEventListener('click', event => {
    if (event.target !== dialog) return;
    const r = dialog.getBoundingClientRect();
    if (event.clientX < r.left || event.clientX > r.right ||
        event.clientY < r.top || event.clientY > r.bottom) dialog.close();
  });
  // The dialog's close event runs on a later frame. A fast keyboard change
  // can already have reopened the same viewer with a different lesson.
  dialog.addEventListener('close', () => {
    if (!dialog.open) clearStage();
  });

  function clearStage() {
    const video = stage.querySelector('video');
    stage.replaceChildren();
    if (video) {
      video.pause();
      if (video.dataset.localTrack) URL.revokeObjectURL(video.dataset.localTrack);
      video.removeAttribute('src');
      video.load();
    }
  }

  function play(a) {
    const video = document.createElement('video');
    video.controls = true;
    video.playsInline = true;
    video.setAttribute('aria-label', a.dataset.device + ' tutorial');
    const text = document.createElement('track');
    Object.assign(text, {src:a.dataset.caption, kind:'captions', label:'English', srclang:'en'});
    const local = [...document.querySelectorAll('template[data-vtt]')].find(t => t.dataset.vtt === a.dataset.caption);
    if (local) {
      const blob = new Blob([local.content.textContent], {type:'text/vtt'});
      video.dataset.localTrack = URL.createObjectURL(blob);
      text.src = video.dataset.localTrack;
    }
    video.append(text);
    video.src = a.href;
    showMedia(a, a.dataset.device + ' tutorial', video);
    video.addEventListener('error', () => {
      if (!stage.contains(video)) return;
      clearStage();
      const info = document.createElement('p');
      const download = document.createElement('a');
      download.href = a.href;
      download.textContent = 'Open the MP4';
      info.append('Playback unavailable. ', download, ' or close this window to follow the written steps.');
      stage.replaceChildren(info);
    });
    // If the browser disallows playback, leave the native controls available.
    video.play().catch(() => {});
  }

  document.addEventListener('click', e => {
    const a = e.target.closest('a');
    if (!a || !plainClick(e)) return;
    if (a.getAttribute('href') === '#devices' || articles.some(article => '#' + article.id === a.getAttribute('href'))) {
      e.preventDefault();
      if (a.hash !== location.hash) history.pushState(null, '', a.hash);
      choose();
      return;
    }
    if (a.matches('.watch') && canShow) {
      e.preventDefault();
      play(a);
      return;
    }
    if (!a.matches('.step, .focus-photo') || !canShow) return;
    e.preventDefault();
    const panel = a.closest('article');
    const target = panel.querySelector('.focus-photo');
    const step = a.matches('.step');
    const zoom = !step || compact.matches || a.hasAttribute('aria-current');
    if (step) {
      panel.querySelectorAll('.step').forEach(link => link.removeAttribute('aria-current'));
      a.setAttribute('aria-current','step');
      target.href = a.href;
      const image = target.querySelector('img');
      image.alt = a.dataset.alt;
      image.src = a.href;
      target.setAttribute('aria-label','Enlarge ' + a.querySelector('.step-title').textContent + ' screenshot');
    }
    if (zoom) {
      const picture = new Image();
      picture.alt = target.querySelector('img').alt;
      picture.src = target.href;
      const selection = panel.querySelector('.step[aria-current]');
      const caption = selection ? selection.querySelector('.instruction').textContent : picture.alt;
      showMedia(a, label(panel) + (selection ? ' · ' + selection.querySelector('.step-title').textContent : ''), picture, caption);
    }
  });

  picker.addEventListener('change', () => {
    if (location.hash !== '#' + picker.value) history.pushState(null,'','#' + picker.value);
    choose();
  });
  window.addEventListener('hashchange', () => choose());
  document.documentElement.classList.add('js');
  chooser.hidden = false;
  const setup = [...document.querySelectorAll('.setup')];
  if (compact.matches) setup.forEach(d => { d.open = false; });
  let collapsed = [];
  window.addEventListener('beforeprint', () => {
    collapsed = setup.filter(d => !d.open);
    collapsed.forEach(d => { d.open = true; });
  });
  window.addEventListener('afterprint', () => collapsed.forEach(d => { d.open = false; }));
  choose(true);
  // Safari may apply native fragment positioning after the deferred script.
  if (location.hash) window.addEventListener('load', () => {
    if (scrollY === Math.round(current().getBoundingClientRect().top + scrollY)) scrollTo(0,0);
  }, {once:true});
})();
