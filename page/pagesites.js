// Page side of the ready made actions.
if (!__alice.sc) (() => {
  const J = __alice, { q, wait, fire, clean, visible, value } = J, $ = s => document.querySelector(s), $$ = s => [...document.querySelectorAll(s)];
  J.whereSel = (s, z = Math.max(1, Math.round(outerWidth / innerWidth * 20) / 20)) => { const e = q(s); if (!e) throw Error('The button is gone.'); e.scrollIntoView({ block: 'center', behavior: 'instant' }); return J.where(e, z); };

  // SoundCloud
  const scPlaying = () => $('.playControls__play.playing, .playControl.playing');
  const scTitle = () => clean($('.playbackSoundBadge__titleLink')?.getAttribute('title'));
  J.scFirst = async (n = 1) => {
    const S = '.searchList__item .sc-button-play, .soundList__item .sc-button-play, .lazyLoadingList .sc-button-play, .badgeList__item .sc-button-play, .playableTile .sc-button-play';
    const b = await wait(() => $$(S)[n - 1], 9000);
    if (!b) { if (/signin|login/.test(location.href) || q('.loginButton')) throw Error('SoundCloud needs you to sign in first.'); return null; }
    if (!b.classList.contains('sc-button-pause')) fire(b);
    let on = await wait(scPlaying, 2000);
    if (!on && $('.playControls__play')) { fire($('.playControls__play')); on = await wait(scPlaying, 1500); }
    return { playing: !!on, title: scTitle(), sel: n > 1 ? '.playControls__play' : scPlaying() || !$('.playControls__play') || !visible($('.playControls__play')) ? S : '.playControls__play' };
  };
  J.sc = async a => {
    const b = { pause: '.playControls__play', resume: '.playControls__play', next: '.playControls__next', previous: '.playControls__prev', like: '.playbackSoundBadge__like' }[a], e = $(b);
    if (!e) throw Error('Nothing is loaded in SoundCloud.');
    const on = !!scPlaying();
    if (a === 'pause' && !on || a === 'resume' && on) return { text: 'Already.' };
    if (a === 'like' && e.classList.contains('sc-button-selected')) return { text: 'Already liked.' };
    fire(e);
    if (a === 'resume' && !await wait(scPlaying, 1200)) return { click: b };
    return { text: a === 'pause' ? 'Paused.' : 'Done.' };
  };

  // YouTube
  const vid = () => $('#movie_player video, video.html5-main-video, video');
  J.ytFirst = async (n = 1) => (await wait(() => $$('ytd-video-renderer a#video-title[href*="/watch"]')[n - 1] || (n === 1 && !/results/.test(location.pathname) && $('ytd-rich-item-renderer a[href*="/watch"]'))))?.href;
  J.ytStart = async () => {
    const v = await wait(vid, 9000); if (!v) return null;
    if (v.paused) await wait(() => !v.paused, 1500);
    if (v.paused) await v.play().catch(() => {});
    return { playing: !v.paused, title: clean(document.title.replace(/ - YouTube$/, '')), sel: '.ytp-large-play-button, .ytp-play-button, #movie_player' };
  };
  J.ytFocus = () => { $('#movie_player')?.focus(); };
  J.yt = async a => {
    const v = vid(); if (!v) throw Error('No video is open.');
    if (a === 'pause') { v.pause(); return { text: 'Paused.' }; }
    if (a === 'resume') { await v.play().catch(() => {}); return v.paused ? { click: '.ytp-play-button, #movie_player' } : { text: 'Playing.' }; }
    const S = '.ytp-skip-ad-button, .ytp-ad-skip-button-modern, .ytp-ad-skip-button', ad = q(S);
    if (ad) { fire(ad); return await wait(() => !q(S), 600) ? { text: 'Skipped the ad.' } : { click: S }; }
    if ($('.ad-showing')) throw Error("This ad can't be skipped yet.");
    if (a === 'previous') { history.back(); return { text: 'Done.' }; }
    const n = $('.ytp-next-button'); if (!n) throw Error('No next video.');
    n.click(); return { text: 'Next video.' };
  };

  // X. Its markup has no stable ids any more, so this goes by role and label.
  const loginX = () => /^\/(login|i\/flow)/.test(location.pathname) || q('a[href="/login"], [data-testid=loginButton]');
  J.xRead = async what => {
    const all = () => $$('article').filter(e => clean(e.innerText).length > 5);
    await wait(() => all().length || loginX(), 9000);
    if (loginX()) throw Error('X needs you to sign in first.');
    await new Promise(r => setTimeout(r, 300));
    return { text: all().slice(0, 15).map((e, i) => {
      const link = e.querySelector('a[href*="/status/"]')?.href.match(/^.*\/status\/\d+/)?.[0] || '', body = clean(e.querySelector('div[lang]')?.innerText), who = clean(e.innerText).match(/@\w+/)?.[0] || '';
      return `${i + 1}. ${link && who ? who + ': ' : ''}${(link && body ? body : clean(e.innerText)).slice(0, 280)}${link ? ' | ' + link : ''}`;
    }).join('\n') || `No ${what}.` };
  };
  // Repost, like and bookmark, on the post the user is looking at. All three can be undone.
  const ACT = { repost: [/\brepost$/i, /\breposted$/i, 'retweet', 'unretweet'], like: [/\blike$/i, /\bliked$/i, 'like', 'unlike'], bookmark: [/\bbookmark$/i, /\bbookmarked$/i, 'bookmark', 'removeBookmark'] };
  const DONE = { repost: 'Reposted', like: 'Liked', bookmark: 'Bookmarked', unrepost: 'Repost undone', unlike: 'Like removed', unbookmark: 'Bookmark removed' };
  J.xAct = async (what, url = '') => {
    const undo = what.startsWith('un'), [plain, active, idOn, idOff] = ACT[what.replace(/^un/, '')] || [], cards = () => $$('article').filter(visible);
    if (!plain) throw Error('Unknown action.');
    await wait(() => cards().length || loginX(), 9000);
    if (loginX()) throw Error('X needs you to sign in first.');
    const id = (url || location.pathname).match(/status\/(\d+)/)?.[1], seen = e => { const r = e.getBoundingClientRect(); return Math.min(r.bottom, innerHeight) - Math.max(r.top, 0); };
    // An open post first, if it is still on screen. Otherwise the one in the middle.
    const named = id && await wait(() => cards().find(e => [...e.querySelectorAll('a[href*="/status/"]')].some(a => a.pathname.split('/')[3] === id)), url ? 9000 : 1500);
    if (url && !named) throw Error("I can't find that post.");
    const mid = e => { const r = e.getBoundingClientRect(), m = innerHeight / 2; return r.top <= m && r.bottom >= m ? 0 : Math.min(Math.abs(r.top - m), Math.abs(r.bottom - m)); };
    const card = named && (url || seen(named) > 60) ? named : cards().sort((a, b) => mid(a) - mid(b))[0];
    if (!card) throw Error("I don't see a post.");
    const button = (re, tid) => [...card.querySelectorAll('button, [role=button]')].find(b => visible(b) && (b.getAttribute('data-testid') === tid || re.test(clean(b.getAttribute('aria-label') || ''))));
    const off = () => button(plain, idOn), on = () => button(active, idOff), who = clean(card.innerText).match(/@\w+/)?.[0] || '', say = t => ({ text: t + (who ? ' ' + who : ''), front: true });
    if (undo ? !on() && off() : on()) return say(undo ? 'Nothing to undo for' : 'Already ' + DONE[what].toLowerCase());
    const b = undo ? on() : off();
    if (!b) throw Error("I can't find that button on the post.");
    // The page should look untouched afterwards: same place, no label hanging over the button
    const y = scrollY, tidy = () => {
      const now = (undo ? off() : on()) || b, o = { bubbles: true, relatedTarget: document.body };
      for (const e of new Set([b, now])) { e.dispatchEvent(new PointerEvent('pointerout', o)); e.dispatchEvent(new MouseEvent('mouseout', o)); e.dispatchEvent(new PointerEvent('pointerleave')); e.dispatchEvent(new MouseEvent('mouseleave')); }
      if (document.activeElement && card.contains(document.activeElement)) document.activeElement.blur();
      if (Math.abs(scrollY - y) > 1) scrollTo({ top: y, behavior: 'instant' });
    };
    fire(b, true);
    if (what.endsWith('repost')) {      // X asks again in a little menu
      const re = undo ? /^undo repost$/i : /^repost$/i, item = await wait(() => $$('[role=menuitem], [data-testid$=etweetConfirm]').find(e => visible(e) && re.test(clean(e.innerText))), 4000);
      if (!item) throw Error("X's repost menu didn't open.");
      fire(item, true);
    }
    const took = await wait(() => undo ? off() && !on() : on(), 5000);
    // X hands focus back to the button a moment later
    tidy(); for (const t of [120, 400, 900]) setTimeout(tidy, t);
    if (!took) throw Error("X didn't take it. Check the window.");
    return say(DONE[what]);
  };
  J.xSend = async approved => {
    const on = () => { const d = q('[role=dialog]'); return d && J.drafts(d).length && [...d.querySelectorAll('button')].find(b => visible(b) && !b.disabled && /^(post|reply)$/i.test(clean(b.innerText))); };
    const b = await wait(() => on() || loginX(), 10000);
    if (loginX()) throw Error('X needs you to sign in first.');
    if (!b) throw Error("The post isn't ready. It may be too long.");
    const g = J.gate(b, clean(b.innerText), null, approved); if (g) return g;
    fire(b);
    if (!await wait(() => !on(), 6000)) throw Error("X didn't confirm the post. Check the window.");
    return { text: 'Posted.' };
  };

  // Gmail
  J.gmGo = async h => { const old = $$('tr.zA').find(visible); if (location.hash !== h) { location.hash = h; await wait(() => { const r = $$('tr.zA').find(visible); return r && r !== old; }, 2500); } };
  const rows = () => $$('tr.zA').filter(visible);
  J.gmList = async () => {
    await wait(() => rows().length || $$('td.TC, .TD').some(visible), 12000);
    if (!location.hostname.startsWith('mail.')) throw Error('Gmail needs you to sign in first.');
    return { text: rows().slice(0, 15).map((r, i) => { const s = r.querySelector('.yW span[email], .yX span[email]'); return `${i + 1}. ${r.classList.contains('zE') ? '(unread) ' : ''}${clean(s?.getAttribute('name') || r.querySelector('.yW')?.innerText)} | ${clean(r.querySelector('.bog, .bqe')?.innerText)} | ${clean(r.querySelector('.y2')?.innerText).slice(0, 120)}`; }).join('\n') || 'No emails.' };
  };
  J.gmOpen = async i => {
    const r = rows()[i - 1]; if (!r) throw Error('No email with that number. List them first.');
    fire(r.querySelector('.bog, .y6, .xY') || r);
    if (!await wait(() => $$('.a3s').filter(visible).length, 6000)) throw Error("The email didn't open.");
    await new Promise(r => setTimeout(r, 200));
    const from = $$('.gD[email]').filter(visible).pop();
    return { text: `From ${from?.getAttribute('name')} <${from?.getAttribute('email')}>\nSubject: ${clean($('h2.hP')?.innerText)}\n\n${$$('.a3s').filter(visible).pop().innerText.trim().slice(0, 6000)}` };
  };
  const gmBody = () => $$('div[contenteditable=true][role=textbox]').filter(visible).pop();
  J.gmReply = async text => {
    if (!gmBody()) {
      const b = $$('.ams.bkH, [role=button][data-tooltip^="Reply"], [role=button][aria-label^="Reply"], [role=link].ams').filter(visible).filter(e => !/all/i.test(J.label(e))).pop();
      if (!b) throw Error('Open the email first.');
      fire(b);
    }
    const e = await wait(gmBody, 5000); if (!e) throw Error("The reply box didn't open.");
    e.focus(); const s = getSelection(), r = document.createRange(); r.setStart(e, 0); r.collapse(true); s.removeAllRanges(); s.addRange(r);
    document.execCommand('insertText', false, text);
  };
  J.gmSend = async approved => {
    const get = () => $$('[role=button][data-tooltip^="Send"], [role=button][aria-label^="Send"], .T-I.aoO').filter(visible).pop();
    const b = await wait(get, 12000); if (!b) throw Error("The email draft isn't open.");
    await wait(() => J.outgoing(b).text, 3000);
    const g = J.gate(b, 'Send', null, approved); if (g) return g;
    fire(b);
    if (!await wait(() => !b.isConnected || !visible(b) || $$('.bAq').some(e => /sent/i.test(e.innerText)), 8000)) throw Error("Gmail didn't confirm it was sent. Check the window.");
    return { text: 'Sent.' };
  };

  // Discord
  const norm = s => clean(s).toLowerCase().replace(/[^a-z0-9 ]+/g, ' ').replace(/\s+/g, ' ').trim();
  const dcBox = () => q('[role=textbox][data-slate-editor=true]');
  const dcHere = () => clean(dcBox()?.getAttribute('aria-label')).replace(/^Message /, '') || clean(document.title);
  // How alike two names sound on paper: 1 is the same, 0 is nothing in common.
  const alike = (x, y) => {
    x = norm(x).replace(/ /g, ''); y = norm(y).replace(/ /g, ''); if (!x || !y) return 0;
    let p = [...Array(y.length + 1).keys()];
    for (let i = 1; i <= x.length; i++) { const c = [i]; for (let j = 1; j <= y.length; j++) c[j] = Math.min(p[j] + 1, c[j - 1] + 1, p[j - 1] + (x[i - 1] !== y[j - 1])); p = c; }
    return 1 - p[y.length] / Math.max(x.length, y.length);
  };
  const best = (list, want, min) => list.map(o => ({ ...o, s: norm(o.name) === norm(want) ? 2 : alike(o.name, want) })).sort((a, b) => b.s - a.s).find(o => o.s >= min);
  // Discord's Quick Switcher finds every server, also those inside closed folders.
  const dcInput = () => q('input[aria-label="Quick Switcher"]');
  const dcSearch = async text => {
    if (!dcInput()) document.body.dispatchEvent(new KeyboardEvent('keydown', { key: 'k', code: 'KeyK', keyCode: 75, which: 75, metaKey: true, bubbles: true, cancelable: true }));
    const i = await wait(dcInput, 3000); if (!i) throw Error("Discord's search didn't open.");
    J.fill(i, text); await new Promise(r => setTimeout(r, 500));
    return [...(i.closest('[role=dialog]') || document).querySelectorAll('[role=option]')].map(e => ({ e, name: clean(e.innerText.split('\n').find(l => l.trim())) }));
  };
  const dcClose = () => { const i = dcInput(); if (i) J.press(i, 'Escape'); };
  J.dcOpen = async (target, server) => {
    if (!await wait(() => $('nav a[href^="/channels/"], [data-list-item-id^="private-channels"], [data-list-item-id^="guildsnav___"]') || q('input[name=password]'), 15000) || q('input[name=password]')) throw Error('Discord needs you to sign in first.');
    let names = [];
    if (server) {
      let o = best(await dcSearch('*' + server), server, 0.6);
      if (!o) { const all = await dcSearch('*'); names = all.map(x => x.name); o = best(all, server, 0.55); }
      if (!o) { dcClose(); throw Error(`No server sounds like ${server}. Servers: ${names.join(', ').slice(0, 400)}`); }
      const was = location.pathname; fire(o.e); await wait(() => location.pathname !== was && dcBox(), 3500); server = o.name;
    }
    if (target) {
      const T = norm(target), n = e => norm((e.getAttribute('aria-label') || e.innerText).replace(/^unread,?\s*/i, '').replace(/\((text|voice|announcement|forum)[^)]*\)|, .*$/gi, ''));
      const hit = () => { const l = $$('a[data-list-item-id^="channels___"], a[href^="/channels/@me/"]'); return l.find(e => n(e) === T) || l.find(e => n(e).startsWith(T)) || (server && l.find(e => n(e).includes(T))); };
      const e = server ? await wait(hit, 2500) : hit(), was = location.pathname;
      if (e) { if (!e.href || new URL(e.href).pathname !== was) { fire(e); await wait(() => location.pathname !== was, 4000); } }
      else {
        const o = !server && best(await dcSearch(target), target, 0.55); if (!o) { dcClose(); throw Error(`I can't find ${target} in ${server || 'Discord'}.`); }
        fire(o.e); await wait(() => location.pathname !== was, 4000);
      }
    }
    await wait(dcBox, 4000);
    return { text: `Opened ${dcHere()}${server ? ' in ' + server : ''}`, servers: names };
  };
  J.dcRead = async () => {
    await wait(() => $('li[id^="chat-messages-"]'), 5000);
    let who = '';
    return { text: dcHere() + '\n' + $$('li[id^="chat-messages-"]').slice(-25).map(m => { who = clean(m.querySelector('[id^="message-username-"]')?.innerText) || who; return `${who}: ${clean(m.querySelector('[id^="message-content-"]:not([class*=replied])')?.innerText).slice(0, 400) || '(attachment)'}`; }).join('\n') };
  };
  // Discord's editor notices a new selection a moment later, so give it time before deleting.
  J.dcClear = async () => {
    for (let k = 0; k < 4; k++) {
      const b = dcBox(); if (!b || !value(b)) return !!b;
      b.focus(); const s = getSelection(), r = document.createRange(); r.selectNodeContents(b); s.removeAllRanges(); s.addRange(r);
      await new Promise(r => setTimeout(r, 120));
      b.dispatchEvent(new InputEvent('beforeinput', { inputType: 'deleteContentBackward', bubbles: true, cancelable: true }));
      await new Promise(r => setTimeout(r, 120));
    }
    return !value(dcBox());
  };
  J.dcDraft = async text => {
    if (!await wait(dcBox, 5000)) throw Error('Open a channel or DM first.');
    if (!await J.dcClear()) throw Error("The message box already has text I couldn't clear.");
    J.fill(dcBox(), text);
    const same = () => clean(value(dcBox())) === clean(text);
    if (!await wait(same, 1500)) throw Error("Discord didn't take the text correctly, so nothing was sent.");
  };
  J.dcSend = async approved => {
    const b = dcBox(); if (!b) throw Error('Open a channel or DM first.');
    const g = J.gate(b, 'Send', null, approved); if (g) return g;
    b.focus(); J.press(b, 'Enter');
    if (!await wait(() => !value(dcBox()), 1500)) return { trusted: { key: 'return' } };
    return { text: 'Sent.' };
  };
})();
