// Injected on demand into the page Alice is working on. Nothing runs on pages otherwise.
if (!window.__alice) window.__alice = (() => {
  const J = {}, refs = [], nums = new WeakMap(); let base = 0;
  // A control keeps its number while the page is open, and no two pages share one. So steps planned from one look still hit the right thing.
  const num = e => { let n = nums.get(e); if (!n) { refs.push(e); nums.set(e, n = base + refs.length); } return n; };
  const CTRL = 'a[href],button,input,textarea,select,summary,[contenteditable=""],[contenteditable=true],[contenteditable=plaintext-only],[role=button],[role=link],[role=tab],[role=menuitem],[role=menuitemradio],[role=menuitemcheckbox],[role=checkbox],[role=radio],[role=switch],[role=option],[role=combobox],[role=textbox],[role=searchbox],[onclick]';
  const ALWAYS = /\b(send|repost|retweet|quote|publish|submit|delete|remove|discard|trash|erase|unsend|block|leave|pay|buy|purchase|order|checkout|check out|donate|transfer|withdraw|deposit|swap|trade|sell|bid|subscribe|confirm|approve|report spam|empty|deactivate|authorize|complete (?:reservation|booking)|book now|request to book)\b/i;
  const IFDRAFT = /\b(post|reply|tweet|comment|share|forward|save|update|done|ok|yes|continue|next|create|add|invite)\b/i;
  // The same words when they mean something harmless: a day in a calendar, a way to sort, a list of past orders, a filter that is taken off
  const HARMLESS = /\bcheck-?\s?out (date|day|time)s?\b|\b(sort|order) by\b|\bsort order\b|\border (history|status|details)\b|\b(your|my|past|recent|previous|all|view|track) orders?\b|\bremove (this |all |the )?(filters?|dates?)\b|\bremove filter\b|\bpay (later|over time) (info|details)\b/gi;
  // Whatever names a day, or both ends of a stay, is about dates. "Check out" in it has nothing to do with paying.
  const DATED = /\bcheck-?\s?in\b|\b(?:jan|feb|mar|apr|may|june?|july?|aug|sept?|oct|nov|dec)[a-z]*\.? \d|\d (?:jan|feb|mar|apr|may|june?|july?|aug|sept?|oct|nov|dec)[a-z]*\b|\b(?:mon|tues|wednes|thurs|fri|satur|sun)day\b|\badd dates?\b/i;
  const clean = s => (s || '').replace(/\s+/g, ' ').trim();
  const split = s => (s || '').replace(/([a-z])([A-Z])/g, '$1 $2').replace(/[_-]/g, ' ');
  const visible = e => e.checkVisibility ? e.checkVisibility({ visibilityProperty: true, opacityProperty: false }) && e.getClientRects().length > 0 : e.getClientRects().length > 0;
  const editable = e => e && (e.isContentEditable || e.tagName === 'TEXTAREA' || (e.tagName === 'INPUT' && !/^(button|submit|checkbox|radio|file|image|reset|range|color|hidden)$/.test(e.type)));
  const value = e => e.isContentEditable ? e.innerText.replace(/\u200b|\ufeff/g, '').replace(/\n\n/g, '\n').trim() : (e.value || '').trim();
  const label = e => {
    const by = e.getAttribute('aria-labelledby');
    return clean(e.getAttribute('aria-label') || (by && by.split(' ').map(i => document.getElementById(i)?.innerText || '').join(' ')) || (editable(e) ? '' : e.innerText) ||
      e.getAttribute('title') || e.getAttribute('data-tooltip') || e.getAttribute('placeholder') || (e.labels && e.labels[0]?.innerText) || e.querySelector?.('img[alt],svg[aria-label]')?.getAttribute('alt') ||
      (e.type === 'submit' || e.type === 'button' ? e.value : '') || e.name || '').slice(0, 100);
  };
  const secret = e => e.type === 'password' || /^(cc-|one-time-code|current-password|new-password)/.test(e.autocomplete || '') ||
    /card.?(number|num|no)|cardnumber|\bcvv|\bcvc|security.?code|password|passcode|routing|\bssn\b/i.test([e.name, e.id, e.getAttribute('aria-label'), e.placeholder].join(' '));
  const isSearch = e => !!e && e.tagName !== 'TEXTAREA' && !(e.isContentEditable) && (e.type === 'search' || e.getAttribute('role') === 'searchbox' || !!e.closest('[role=search],form[action*=search]') || /search|^q$|find|filter|switcher/i.test([e.name, e.placeholder, e.getAttribute('aria-label'), e.id].join(' ')));
  const drafts = root => [...(root || document).querySelectorAll('textarea,[contenteditable=true],[contenteditable=""],[contenteditable=plaintext-only],[role=textbox]')].filter(e => visible(e) && !isSearch(e) && !/recaptcha/.test(e.name || '') && editable(e) && value(e));

  // What is about to go out, read from the page itself and never from the model.
  J.outgoing = el => {
    const a = document.activeElement, h = location.hostname;
    const box = el.closest('[role=dialog],form,.M9,.aoI,.ip') || document;
    const list = drafts(box).length ? drafts(box) : drafts();
    const body = editable(el) && value(el) ? el : editable(a) && list.includes(a) ? a : list.sort((x, y) => value(y).length - value(x).length)[0];
    let to = '', extra = '';
    if (h === 'mail.google.com') {
      const root = (body || el).closest('.M9,.aoI,.ip,[role=dialog]') || document;
      const chips = [...root.querySelectorAll('[data-hovercard-id*="@"],span[email]')].filter(e => !e.closest('.gmail_quote,.a3s')).map(e => e.getAttribute('data-hovercard-id') || e.getAttribute('email'));
      const inputs = [...root.querySelectorAll('input[name=to],input[name=cc],input[name=bcc],textarea[name=to],input[aria-label*="ecipients"]')].map(e => e.value);
      to = [...new Set([...chips, ...inputs].map(clean).filter(Boolean))].join(', ');
      const s = root.querySelector('input[name=subjectbox]'); if (s && s.value) extra = 'Subject: ' + s.value + '\n\n';
    } else if (/(^|\.)(x|twitter)\.com$/.test(h)) {
      const dlg = (body || el).closest('[role=dialog]') || document;
      const who = clean([...clean(dlg.innerText).matchAll(/replying to\s+((?:@\w+[\s,]*(?:and\s+)?)+)/gi)].pop()?.[1]);
      const isReply = /reply/i.test(label(el)) || /in_reply_to/.test(location.search) || (/\/status\//.test(location.pathname) && !/compose|intent/.test(location.pathname));
      to = /\/messages|\/chat/.test(location.pathname) ? 'X direct message: ' + document.title : isReply ? 'public reply on X' + (who ? ' to ' + who : '') : 'public post on X';
    } else if (h.endsWith('discord.com')) { const n = clean((body || el).getAttribute('aria-label')).replace(/^Message /, ''); to = (n && !/^send/i.test(n) ? n : clean(document.title)) + ' on Discord'; }
    if (!to) to = clean(document.title).slice(0, 80) + ' (' + h + ')';
    return { to, text: body ? extra + value(body) : '' };
  };

  J.risk = el => {
    const l = split([label(el), el.getAttribute('data-testid'), el.getAttribute('data-tooltip'), el.id].join(' ')).replace(HARMLESS, ' ').replace(/\bcheck-?\s?out\b/gi, m => DATED.test(label(el)) ? ' ' : m);
    // Ticking or picking something can be undone. What makes it count is a button of its own.
    if (el.matches('[role=checkbox],[role=radio],[role=tab],[role=option],input[type=checkbox],input[type=radio]')) return false;
    const form = el.closest('form'), submits = (el.type === 'submit' || el.type === 'image') && form && ![...form.elements].some(isSearch) && form.elements.length > 1;
    const button = el.tagName !== 'A' || el.getAttribute('role') === 'button';
    if (ALWAYS.test(l) && (button || /\b(delete|remove|pay|buy|unsubscribe)\b/i.test(l))) return true;
    if (submits) return true;
    const has = drafts().length > 0;
    return has && button && !editable(el) && (!label(el) || IFDRAFT.test(l));
  };
  J.gate = (el, verb, then, approved) => {
    const o = J.outgoing(el);
    if (approved) { if (approved.to !== o.to || approved.text !== o.text) throw Error('The text or recipient changed after approval, so nothing was sent.'); return null; }
    return { confirm: { verb: verb || label(el).slice(0, 30) || 'Click unlabeled button', to: o.to, text: o.text, then } };
  };

  // `still`: press it where it is, without moving the page or hovering
  J.fire = (el, still) => {
    const at = el.getBoundingClientRect(), top = document.elementFromPoint(at.x + at.width / 2, at.y + at.height / 2);
    if (!still && !(top && (el.contains(top) || top.contains(el) && top !== document.body && top !== document.documentElement))) el.scrollIntoView({ block: 'center', behavior: 'instant' });
    const r = el.getBoundingClientRect(), o = { bubbles: true, cancelable: true, composed: true, view: window, clientX: r.x + r.width / 2, clientY: r.y + r.height / 2, button: 0 };
    if (!still) { el.dispatchEvent(new PointerEvent('pointerover', o)); el.dispatchEvent(new MouseEvent('mouseover', o)); }
    el.dispatchEvent(new PointerEvent('pointerdown', { ...o, buttons: 1, pointerId: 1, isPrimary: true })); el.dispatchEvent(new MouseEvent('mousedown', { ...o, buttons: 1 }));
    if (editable(el)) el.focus();
    el.dispatchEvent(new PointerEvent('pointerup', { ...o, pointerId: 1, isPrimary: true })); el.dispatchEvent(new MouseEvent('mouseup', o));
    el.click();
  };
  J.press = (el, key) => {
    const code = { Enter: 13, Escape: 27, Tab: 9, ArrowUp: 38, ArrowDown: 40, PageUp: 33, PageDown: 34 }[key], o = { key, code: key, keyCode: code, which: code, bubbles: true, cancelable: true, composed: true };
    const go = el.dispatchEvent(new KeyboardEvent('keydown', o)); if (go) el.dispatchEvent(new KeyboardEvent('keypress', o)); el.dispatchEvent(new KeyboardEvent('keyup', o));
    return go;
  };
  const card = s => (s.match(/(?:\d[ -]?){13,19}/g) || []).some(m => [...m.replace(/\D/g, '')].reverse().reduce((a, c, i) => a + (i % 2 ? (c * 2 > 9 ? c * 2 - 9 : c * 2) : +c), 0) % 10 === 0);
  J.fill = (el, text) => {
    if (secret(el)) throw Error('Passwords, codes and card numbers are off limits. The user must type it.');
    if (card(text)) throw Error('Card numbers are off limits. The user must type it.');
    el.focus();
    if (el.isContentEditable) {
      const s = getSelection(), r = document.createRange(); r.selectNodeContents(el); s.removeAllRanges(); s.addRange(r);
      if (el.matches('[data-slate-editor]')) {   // Discord
        const d = new DataTransfer(); d.setData('text/plain', text);
        el.dispatchEvent(new ClipboardEvent('paste', { clipboardData: d, bubbles: true, cancelable: true }));
      } else document.execCommand('insertText', false, text);
    } else {
      const p = el.tagName === 'TEXTAREA' ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
      Object.getOwnPropertyDescriptor(p, 'value').set.call(el, text);
      el.dispatchEvent(new Event('input', { bubbles: true })); el.dispatchEvent(new Event('change', { bubbles: true }));
    }
  };

  /** The same, letter by letter, so it can be watched. Half a second at most, however long the text is. */
  const typeOut = async (el, text) => {
    if (!secret(el) && !card(text) && !el.isContentEditable && !calmly && !document.hidden && text) {
      el.focus();
      const set = Object.getOwnPropertyDescriptor(el.tagName === 'TEXTAREA' ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype, 'value').set, step = Math.ceil(text.length / 20);
      for (let i = step; i < text.length && el.isConnected; i += step) { set.call(el, text.slice(0, i)); el.dispatchEvent(new InputEvent('input', { bubbles: true, inputType: 'insertText', data: text.slice(i - step, i) })); await sleep(26); }
      // Some fields are swapped for a new one as soon as something is typed
      if (!el.isConnected && editable(document.activeElement) && !document.activeElement.isContentEditable) el = document.activeElement;
    }
    J.fill(el, text); return el;
  };

  J.wait = (fn, ms = 8000) => new Promise(res => {
    let r = fn(); if (r) return res(r);
    let t; const check = () => { r = fn(); if (r) { done(r); } }, done = v => { mo.disconnect(); clearInterval(iv); clearTimeout(t); res(v); };
    const mo = new MutationObserver(check), iv = setInterval(check, 250);
    mo.observe(document, { subtree: true, childList: true, attributes: true, attributeFilter: ['class', 'aria-label', 'aria-pressed'] });
    t = setTimeout(() => done(null), ms);
  });
  // A site asking for a real person. Alice never answers these; the user does.
  const PERSON = /(verify|confirm|prove)( that)? (you('|’)?re|you are)( a)? (human|person|not a robot)|\bi('|’)?m (a )?human|\bi am (a )?human|\bi('|’)?m not a robot|\bi am not a robot|are you a (human|robot)|press (and|&) hold|slide to (verify|complete|unlock|continue)|slide the (piece|puzzle|slider)|drag the (slider|piece|puzzle)|unusual traffic|enter the characters you see|checking your browser|review the security of your connection/i;
  J.human = () => {
    const shown = e => { const r = e.getBoundingClientRect(); return visible(e) && r.width > 60 && r.height > 40 && r.bottom > 0 && r.top < innerHeight; };
    if ([...document.querySelectorAll('iframe')].some(f => /recaptcha\/.*bframe|hcaptcha\.com.*challenge|arkoselabs|funcaptcha/.test(f.src) && shown(f))) return 'Solve the puzzle';
    const words = t => /press (and|&) hold/i.test(t) ? 'Press and hold' : /\b(slide|drag) (to|the)\b/i.test(t) ? 'Slide it' : /characters you see/i.test(t) ? 'Type the letters' : 'Tick the box';
    const page = clean(document.body?.innerText).slice(0, 4000);
    if (page.length < 1500 && PERSON.test(page)) return words(page);
    if (page.length < 700 && /(^|\.)amazon\./.test(location.hostname) && /continue shopping/i.test(page)) return 'Click Continue';
    for (const d of document.querySelectorAll('[role=dialog],[role=alertdialog],dialog[open],[aria-modal=true]')) { const t = clean(d.innerText); if (shown(d) && t.length < 1500 && PERSON.test(t)) return words(t); }
    return '';
  };
  /** Dialogs a person would see in front of the page. */
  J.pops = () => {
    const all = [...document.querySelectorAll('[role=dialog],[role=alertdialog],dialog[open],[aria-modal=true]')].filter(e => {
      const r = e.getBoundingClientRect(); if (!visible(e) || r.width < 120 || r.height < 50 || r.bottom < 0 || r.top > innerHeight) return false;
      const top = document.elementFromPoint(r.x + r.width / 2, (Math.max(0, r.top) + Math.min(innerHeight, r.bottom)) / 2); return !!top && e.contains(top);
    });
    return all.filter(e => !all.some(o => o !== e && o.contains(e)));
  };
  const still = (quiet, most) => new Promise(res => { let t = setTimeout(end, quiet); const cap = setTimeout(end, most), mo = new MutationObserver(() => { clearTimeout(t); t = setTimeout(end, quiet); }); function end() { clearTimeout(t); clearTimeout(cap); mo.disconnect(); res(); } mo.observe(document, { subtree: true, childList: true }); });
  // Waits for the page to stop changing, briefly, then reads it.
  J.view = async (full, from, fresh) => {
    // As soon as there is something to read, and it holds still for a moment. Never longer than a person would look at it.
    for (let i = 0; i < 25 && !((document.body?.innerText || '').length > 400 || document.readyState === 'complete' && i > 5); i++) await sleep(100);
    await still(200, 700);
    if (fresh) watch().catch(() => {});      // on the side, nobody waits for it
    const h = J.human(); return h ? { human: h } : { ...J.read(full, from), view: 1 };
  };
  const SHUT = /^(?:(?:close|dismiss)(?: (?:dialog|modal|pop-?up|this|window|banner|sign-?in info\.?))?|got it!?|no,? thanks?|not now|maybe later|skip(?: for now)?|[x\u00d7\u2715\u2716])$/i;
  /** A small pop-up that came up by itself while the page opened: Escape, the way a person would. If that does nothing, its own close button. */
  J.tidy = async () => {
    if (/log-?in|sign-?in|sign-?up|checkout|compose|auth/i.test(location.pathname)) return;
    for (let i = 0; i < 2; i++) {
      const d = J.pops().find(d => clean([...new Set((d.innerText || '').split('\n'))].join(' ')).length < 500 && !d.querySelector('textarea,[contenteditable=true]')); if (!d) return;
      const gone = async ms => { for (let t = 0; t < ms; t += 40) { if (!d.isConnected || !J.pops().includes(d)) return true; await sleep(40); } return false; };
      J.press(d.contains(document.activeElement) ? document.activeElement : d, 'Escape'); if (d.matches('dialog[open]')) d.close();
      if (await gone(360)) continue;
      const b = [...d.querySelectorAll('button,[role=button]')].filter(visible).find(e => SHUT.test(label(e)) && !J.risk(e)); if (!b) return;
      J.fire(b, true); if (!await gone(600)) return;
    }
  };

  // Pop-ups often come a moment after the page. Ones that she or the user opened are left alone.
  const watch = async () => { const was = touched; for (let i = 0; i < 9 && touched === was; i++) { if (J.pops().length && !J.human()) await J.tidy(); await sleep(400); } };

  // MARK: her pointer. A picture only: it can't be clicked, and it goes away by itself.
  const sleep = ms => new Promise(r => setTimeout(r, ms)), calmly = matchMedia('(prefers-reduced-motion: reduce)').matches;
  let ptr, spot = null, fade, turn = 0, touched = 0, acting = false, home = null;
  const draw = () => {
    if (ptr?.isConnected) return ptr;
    const NS = 'http://www.w3.org/2000/svg', v = document.createElementNS(NS, 'svg'), p = document.createElementNS(NS, 'path'), b = document.createElement('b');
    ptr = document.createElement('div'); ptr.setAttribute('aria-hidden', 'true');
    ptr.style.cssText = 'all:initial;position:fixed;inset:auto;left:0;top:0;width:29px;height:29px;margin:0;padding:0;border:0;background:none;overflow:visible;pointer-events:none;z-index:2147483647;opacity:0;filter:drop-shadow(0 4px 9px rgba(0,0,0,.35))';
    v.setAttribute('viewBox', '0 0 28 28'); v.style.cssText = 'display:block;width:29px;height:29px;margin:-4px 0 0 -4px;fill:#d97757;stroke:#fff;stroke-width:2.2;stroke-linejoin:round;transform-origin:4px 4px';
    p.setAttribute('d', 'M4 3.500 23.500 12l-8.300 2.900L12 23.500z'); v.append(p);
    b.textContent = 'Alice'; b.style.cssText = 'position:absolute;left:19px;top:20px;background:#d97757;color:#fff;font:600 12px/1 -apple-system,system-ui,sans-serif;padding:5px 9px 6px;border-radius:3px 11px 11px;white-space:nowrap';
    ptr.append(v, b); document.documentElement.append(ptr);
    return ptr;
  };
  const go = async (x, y, ms = 180) => {
    if (document.hidden) return;
    const p = draw(), from = spot || [innerWidth * .5, 60];
    // Above everything, also above a pop-up that came later
    try { if (p.popover !== 'manual') p.popover = 'manual'; if (!p.matches(':popover-open')) p.showPopover(); else if (document.querySelector('dialog[open],[popover]:popover-open:not([aria-hidden=true])')) { p.hidePopover(); p.showPopover(); } } catch { p.removeAttribute('popover'); }
    if (calmly || Math.hypot(x - from[0], y - from[1]) < 6) ms = 0;
    p.style.transition = 'none'; if (!spot) p.style.transform = `translate(${from[0]}px,${from[1]}px)`; p.getBoundingClientRect();
    p.style.transition = `transform ${ms}ms cubic-bezier(.35,.05,.2,1),opacity 120ms`; p.style.opacity = 1; p.style.transform = `translate(${x}px,${y}px)`; spot = [x, y];
    clearTimeout(fade); fade = setTimeout(() => { p.style.opacity = 0; }, 2600);
    if (ms) await sleep(ms);
  };
  /** Brings a control into view, goes there and presses, all to be seen. */
  const aim = async el => {
    if (document.hidden) return;
    let r = el.getBoundingClientRect();
    if ((r.top < 0 || r.bottom > innerHeight) && r.height < innerHeight) {
      el.scrollIntoView({ block: 'center', behavior: calmly ? 'instant' : 'smooth' });
      for (let i = 0, y = null; i < 9; i++) { await sleep(45); const now = el.getBoundingClientRect().top; if (i > 2 && now === y) break; y = now; }
      r = el.getBoundingClientRect();
    }
    if (!r.width || !r.height || r.bottom < 0 || r.top > innerHeight) return;
    await go(r.x + Math.min(r.width / 2, 170), r.y + r.height / 2);
    if (!calmly) ptr?.firstChild.animate([{ transform: 'scale(1)' }, { transform: 'scale(.78)' }, { transform: 'scale(1)' }], { duration: 190 });
  };
  /** While Claude thinks: down the page a little, from one thing to the next. It never presses anything, and stops the moment the user does something. */
  /** What scrolls here: the page itself, or the biggest part of it that does. */
  const scroller = () => {
    const d = document.scrollingElement || document.documentElement; if (d.scrollHeight > innerHeight + 60) return d;
    let best = d, size = 0;
    for (const e of document.querySelectorAll('main,section,div,ul,[role=list],[role=feed],[role=grid]')) {
      if (e.scrollHeight < e.clientHeight + 60 || e.clientHeight < 200) continue;
      const n = e.clientWidth * e.clientHeight; if (n > size && /auto|scroll/.test(getComputedStyle(e).overflowY) && visible(e)) { best = e; size = n; }
    }
    return best;
  };
  /** Slowly down the page, so the user can look at everything. It goes on by itself until something else happens. */
  const drift = async () => {
    const id = ++turn, box = scroller(); home = null; await sleep(900);
    let last = performance.now(), y = box.scrollTop;
    const step = now => {
      if (id !== turn || acting || document.hidden) return;
      y += Math.min(60, now - last) * .11; last = now; box.scrollTo({ top: y, behavior: 'instant' });
      if (y < box.scrollHeight - box.clientHeight - 2) requestAnimationFrame(step);
    };
    requestAnimationFrame(step);
  };
  J.halt = () => { turn++; home = null; };

  J.stroll = () => { roam().catch(() => {}); };
  const roam = async () => {
    const id = ++turn, off = () => id !== turn || acting || document.hidden;
    if (calmly || acting || document.hidden || J.pops().length || editable(document.activeElement)) return;
    const list = J.items(), box = scroller(); home = [box, box.scrollTop];
    const things = list.length > 2 ? list.map(i => i.c) : [...document.querySelectorAll('h1,h2,h3,a[href],button')].filter(e => { const r = e.getBoundingClientRect(); return visible(e) && r.width > 60 && r.height > 14; }).slice(0, 60);
    const past = new Set();
    for (let i = 0; i < 14; i++) {
      if (off()) return;
      if (i && i < 6) { box.scrollBy({ top: innerHeight * .16, behavior: 'smooth' }); await sleep(330); if (off()) return; }
      const e = things.find(e => { if (past.has(e) || !e.isConnected) return false; const r = e.getBoundingClientRect(), y = r.top + Math.min(r.height / 2, 160); return y > 90 && y < innerHeight - 60 && r.left >= 0 && r.right <= innerWidth + 2; });
      if (!e) { if (i > 5) return; continue; }
      past.add(e); const r = e.getBoundingClientRect(); await go(r.x + Math.min(r.width / 2, 170), r.top + Math.min(r.height / 2, 160), 380); await sleep(240);
    }
  };
  /** She is done: back to where the page was. */
  J.rest = () => { turn++; if (home && Math.abs(home[0].scrollTop - home[1]) > 4) home[0].scrollTo({ top: home[1], behavior: calmly ? 'instant' : 'smooth' }); home = null; if (ptr) ptr.style.opacity = 0; };
  for (const k of ['wheel', 'pointerdown', 'keydown', 'touchmove']) addEventListener(k, e => { if (e.isTrusted) { turn++; touched++; home = null; } }, { capture: true, passive: true });

  /** A page that just opened: the pointer goes to the place where one would start, while Claude thinks. */
  J.ready = () => {
    if (calmly || acting || document.hidden || J.pops().length) return;
    const at = e => { const r = e.getBoundingClientRect(); return visible(e) && r.width > 60 && r.height > 16 && r.top > 0 && r.bottom < innerHeight * .8 && r.left >= 0 && r.right <= innerWidth; };
    const e = [...document.querySelectorAll('input,textarea,button,[role=button],[role=combobox],[role=searchbox]')].filter(at).find(e => isSearch(e) || /^(where|search|destination|location|from|going to|city|address|find)\b/i.test(label(e)));
    if (!e) return; const id = ++turn, r = e.getBoundingClientRect(); sleep(150).then(() => { if (id === turn && !acting) go(r.x + Math.min(r.width / 2, 130), r.y + r.height / 2, 520); });
  };
  let leaving = false; addEventListener('beforeunload', () => { leaving = true; setTimeout(() => { leaving = false; }, 2500); });

  // MARK: finding things by what they are called, or by their place in the list
  const plain = s => clean(s).toLowerCase().replace(/[^\p{L}\p{N}$ ]+/gu, ' ').replace(/ +/g, ' ').trim();
  J.find = (name, field) => {
    const want = plain(name); if (!want) return null;
    const pops = [...J.pops(), ...[...document.querySelectorAll('[role=listbox],[role=menu]')].filter(visible)], up = e => pops.some(p => p.contains(e));
    let all = [...document.querySelectorAll(CTRL)].filter(e => visible(e) && !e.disabled && e.getAttribute('aria-disabled') !== 'true' && e.getBoundingClientRect().width > 0 && (!field || editable(e))).map(e => ({ e, t: plain(label(e) || e.innerText) }));
    if (pops.length) all = [...all.filter(x => up(x.e)), ...all.filter(x => !up(x.e))];
    const some = all.filter(x => ` ${x.t} `.includes(` ${want} `)), first = some[0]?.e, parts = want.split(' ');
    const loose = parts.length > 1 ? all.filter(x => { const w = x.t.split(' '); return w.length < 40 && parts.every(p => w.includes(p)); }).sort((a, b) => a.t.length - b.t.length) : [];
    return (all.find(x => x.t === want) || all.find(x => x.t.startsWith(want + ' ')))?.e || (first && some.every(x => first.contains(x.e) || x.e.contains(first)) ? first : null) || (loose.length && (loose.length === 1 || loose[0].t.length < loose[1].t.length || loose[0].t === loose[1].t) ? loose[0].e : null);
  };
  /** The number of the control with that name. It may still be on its way, so it waits a moment. */
  J.has = async (name, field, from) => {
    if (from && !refs.length) base = from;
    // Pages redraw after a click. Something is only pressed once it is the same thing in the same place twice in a row.
    let was = null, at = '';
    for (let i = 0; i < 26; i++) {
      const e = !leaving && J.find(name, field), r = e && e.getBoundingClientRect(), now = r ? [r.x, r.y, r.width].map(Math.round).join() : '';
      if (e && e === was && now === at) return num(e);
      was = e; at = now; await sleep(e ? 70 : 100);
    }
    return was ? num(was) : null;
  };
  /** The main list on a page, such as homes, products or articles. Empty when it isn't clear which list that is. */
  J.items = () => {
    const groups = new Map(), used = new Set();
    for (const a of [...document.querySelectorAll('a[href]')].slice(0, 600)) {
      if (used.has(a.href) || !/^https?:/.test(a.href) || !visible(a) || a.closest('nav,header,footer,[role=navigation],[role=banner],[role=contentinfo]')) continue;
      // The card is the biggest thing around a link that leads nowhere else
      let c = a; while (c.parentElement && c.parentElement !== document.body && [...c.parentElement.querySelectorAll('a[href]')].every(o => o.href === a.href)) c = c.parentElement;
      const r = c.getBoundingClientRect(); if (r.width < 120 || r.height < 40) continue;
      used.add(a.href); const k = c.tagName + '|' + (c.getAttribute('class') || ''); groups.set(k, [...(groups.get(k) || []), { a, c, r }]);
    }
    const size = g => g.reduce((n, i) => n + i.r.width * i.r.height, 0), [one, two] = [...groups.values()].filter(g => g.length > 2).sort((x, y) => size(y) - size(x));
    return one && (!two || size(one) > size(two) * 1.5) ? one : [];
  };
  J.nth = n => J.items().map(i => ({ ...i, r: i.c.getBoundingClientRect() })).filter(i => i.r.bottom > 60).sort((x, y) => Math.abs(x.r.top - y.r.top) > 40 ? x.r.top - y.r.top : x.r.left - y.r.left)[n - 1]?.a;

  J.q = s => [...document.querySelectorAll(s)].find(visible);

  J.read = (full, from) => {
    if (from && !refs.length) base = from;
    let count = 0;
    const out = [], H = innerHeight, V = innerWidth, pops = J.pops(); let buf = '', size = 0, most = 9000, inside = null; const seen = new Set(), told = new Set();
    const flush = () => { const t = clean(buf); buf = ''; if (t) { out.push(t.slice(0, 600)); size += t.length; } };
    // Something without a height of its own can still hold what is on screen, such as a pop-up at the end of the page
    const near = e => { if (full) return true; const r = e.getBoundingClientRect(); return r.height === 0 || r.width === 0 || r.bottom > -100 && r.top < H * 1.5 && r.right > 0 && r.left < V; };
    // A page marked as hidden because a pop-up is open is still there to be read
    const behind = e => { const r = e.getBoundingClientRect(); return r.width > V * .5 && r.height > H * .5; };
    const walk = n => {
      if (size > most || count > 220 || n !== inside && pops.includes(n)) return;
      if (n.nodeType === 3) { buf += n.data; return; }
      if (n.nodeType !== 1 || /^(SCRIPT|STYLE|NOSCRIPT|TEMPLATE|SVG|HEAD)$/i.test(n.tagName)) return;
      const contents = getComputedStyle(n).display === 'contents';
      if (!contents && (n.getAttribute('aria-hidden') === 'true' && !n.matches(CTRL) && !behind(n) || !(n.checkVisibility?.({ visibilityProperty: true }) ?? true) || !near(n))) return;
      if (n.matches(CTRL)) {
        if (n.tagName === 'A' && n.href) { if (seen.has(n.href) && !label(n) && !clean(n.innerText)) return; seen.add(n.href); }
        flush(); count++; const id = num(n); told.add(n);
        const kind = n.isContentEditable || n.tagName === 'TEXTAREA' ? 'textbox' : n.getAttribute('role') || { A: 'link', BUTTON: 'button', SELECT: 'select', INPUT: n.type || 'input' }[n.tagName] || 'control';
        const name = label(n); let s = `[${id}] ${kind} ${name}`;
        // What a card says besides its name, such as the price
        if (n.hasAttribute('aria-label') || n.hasAttribute('aria-labelledby')) { const has = name.toLowerCase(), more = clean(n.innerText).split(' ').filter(w => !has.includes(w.toLowerCase())); if (more.length > 1) s += ' | ' + more.join(' ').slice(0, 130); }
        if (editable(n)) s += secret(n) ? ' (off limits)' : ` = "${value(n).slice(0, 200)}"`;
        if (n.tagName === 'SELECT') s += ` = "${n.selectedOptions[0]?.text || ''}"`;
        if (n.checked || n.getAttribute('aria-checked') === 'true' || n.getAttribute('aria-pressed') === 'true' || n.getAttribute('aria-selected') === 'true') s += ' (on)';
        out.push(s); size += s.length; return;
      }
      const block = !/^inline/.test(getComputedStyle(n).display);
      if (block) flush();
      for (const c of (n.shadowRoot || n).childNodes) walk(c);
      if (n.tagName === 'SLOT') for (const c of n.assignedNodes()) walk(c);
      if (block) flush();
    };
    for (const p of pops) { out.push('A pop-up is open in front of the page:'); inside = p; most = size + 2600; walk(p); flush(); }
    if (pops.length) out.push('The page behind it:');
    inside = null; most = size + 9000; walk(document.body); flush();
    // Buttons, fields and page numbers that aren't on screen, so nobody has to go looking for them
    if (!full) {
      const far = [], had = new Set(), pages = /^(\d{1,3}|page \d+( of \d+)?|next|next page|previous|previous page|prev|older|newer|(load|show|see|view) (more|all).*|\u203a|\u00bb|>)$/i;
      const rest = [...document.querySelectorAll(CTRL)].filter(e => !told.has(e) && !e.disabled).map(e => ({ e, l: label(e) || clean(e.innerText), link: e.tagName === 'A' || e.getAttribute('role') === 'link' })).filter(x => x.l && x.l.length <= 60);
      const add = (x, k) => { if (far.length < 40 && !had.has(k) && visible(x.e)) { had.add(k); far.push(`[${num(x.e)}] ${x.l}`); } };
      for (const x of rest) if (pages.test(x.l)) add(x, x.l);
      // One of each kind is enough: twenty times "Next photo" says nothing
      for (const x of rest) if (!x.link && !pages.test(x.l)) add(x, plain(x.l).replace(/\d+/g, '#').split(' ').slice(0, 2).join(' '));
      if (far.length) out.push('Further on this page, off screen. These numbers work right away, without scrolling there: ' + far.join(' \u00b7 '));
    }
    return { text: `${document.title} | ${location.href}\n${out.join('\n')}`, top: base + refs.length };
  };

  J.act = async a => { turn++; touched++; acting = true; try { return await act(a); } finally { acting = false; } };
  const act = async a => {
    const h = J.human(); if (h) return { human: h };
    let el = a.ref ? refs[a.ref - base - 1] : a.nth ? J.nth(a.nth) : document.activeElement;
    if (a.ref && !el?.isConnected) throw Error(`Control [${a.ref}] isn't on this page anymore. Use the numbers of the page as it is now.`);
    if (a.nth && !el) throw Error('It is not clear which list they mean.');
    const then = { cmd: 'page.act', args: a };
    if (a.action === 'click') {
      if (J.risk(el)) { const g = J.gate(el, '', then, a.approved); if (g) return g; }
      const link = el.closest('a[target]'); if (link) link.target = '_self';      // one tab
      await aim(el); J.fire(el);
    } else if (a.action === 'type') {
      if (!editable(el)) throw Error('That is not a text field.');
      await aim(el);
      if (!isSearch(el)) J.fire(el, true);      // a click opens what belongs to the field, such as places to choose from
      el = await typeOut(el, a.text || '');
      if (a.enter) return act({ action: 'key', text: 'Enter', ref: num(el) });
    } else if (a.action === 'key') {
      const k = { enter: 'Enter', escape: 'Escape', esc: 'Escape', tab: 'Tab', arrowup: 'ArrowUp', arrowdown: 'ArrowDown', pageup: 'PageUp', pagedown: 'PageDown' }[(a.text || '').toLowerCase()];
      if (!k) throw Error('That key is not allowed.');
      if (k.startsWith('Page')) scrollBy(0, (k === 'PageUp' ? -.9 : .9) * innerHeight);
      else {
        const t = el || document.body;
        if (k === 'Enter' && t !== document.body && !isSearch(t)) {
          if (!editable(t) && !J.risk(t)) { J.fire(t); return { text: 'Done.' }; }
          const g = J.gate(t, 'Send', { cmd: 'page.act', args: { ...a, ref: a.ref } }, a.approved); if (g) return g;
        }
        const go = J.press(t, k);
        if (k === 'Enter' && go && t.form) t.form.requestSubmit();
      }
    } else if (a.action === 'scroll') { 
      const how = (a.text || '').toLowerCase(), box = scroller(), by = calmly ? 'instant' : 'smooth', slow = /slow|browse|through/.test(how);
      if (/\btop\b/.test(how)) box.scrollTo({ top: 0, behavior: by }); else if (/bottom|\bend\b/.test(how)) box.scrollTo({ top: box.scrollHeight, behavior: by });
      else if (!slow) box.scrollBy({ top: (/\bup\b/.test(how) ? -1 : 1) * (/little|bit|slight/.test(how) ? .4 : .85) * innerHeight, behavior: by });
      await sleep(320); if (slow) setTimeout(drift, 0);
    }
    else if (a.action === 'select') {
      await aim(el);
      const o = [...el.options].find(o => o.text.trim().toLowerCase() === (a.text || '').toLowerCase()) || [...el.options].find(o => o.text.toLowerCase().includes((a.text || '').toLowerCase()));
      if (!o) throw Error('No such option.'); el.value = o.value; el.dispatchEvent(new Event('input', { bubbles: true })); el.dispatchEvent(new Event('change', { bubbles: true }));
    } else throw Error('Unknown action.');
    return { text: 'Done.' };
  };

  // Screen position for a real click, used only when a site ignores scripted ones.
  J.where = (el, zoom) => { const r = el.getBoundingClientRect(); return { x: screenX + (r.x + r.width / 2) * zoom, y: screenY + (outerHeight - innerHeight * zoom) + (r.y + r.height / 2) * zoom }; };
  Object.assign(J, { label, value, visible, clean, drafts });
  return J;
})();
