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
  const once = s => s.replace(/(^|\s)(\S.{6,}?)(?:\s+\2)+(?=\s|$)/g, '$1$2');      // many sites write things twice, once to be seen and once to be read aloud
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
    // Under a real mouse the thing pressed is the innermost one, such as the link in a row. Only not another button that lies on top of it.
    const under = document.elementFromPoint(o.clientX, o.clientY), hit = under && el.contains(under) && (under.closest(CTRL) === el || under.closest('a[href]') && !el.closest('a[href]')) ? under : el;
    if (!still) { hit.dispatchEvent(new PointerEvent('pointerover', o)); hit.dispatchEvent(new MouseEvent('mouseover', o)); }
    hit.dispatchEvent(new PointerEvent('pointerdown', { ...o, buttons: 1, pointerId: 1, isPrimary: true })); hit.dispatchEvent(new MouseEvent('mousedown', { ...o, buttons: 1 }));
    if (editable(el)) el.focus();
    hit.dispatchEvent(new PointerEvent('pointerup', { ...o, pointerId: 1, isPrimary: true })); hit.dispatchEvent(new MouseEvent('mouseup', o));
    if (hit.click) hit.click(); else hit.dispatchEvent(new MouseEvent('click', { ...o, detail: 1 }));      // the drawing in a button has no click of its own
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
  /** The page, once it is there. */
  J.view = async (full, from, fresh) => {
    await arrive();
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
  let ptr, spot = null, fade, turn = 0, touched = 0, acting = false;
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
  /** Slowly down the page, when the user asked for it. It goes on until something else happens. */
  const drift = async () => {
    const id = ++turn, box = scroller(); await sleep(600);
    let last = performance.now(), y = box.scrollTop;
    const step = now => {
      if (id !== turn || acting || document.hidden) return;
      y += Math.min(60, now - last) * .11; last = now; box.scrollTo({ top: y, behavior: 'instant' });
      if (y < box.scrollHeight - box.clientHeight - 2) requestAnimationFrame(step);
    };
    requestAnimationFrame(step);
  };
  J.halt = () => { turn++; };

  for (const k of ['wheel', 'pointerdown', 'keydown', 'touchmove']) addEventListener(k, e => { if (e.isTrusted) { turn++; touched++; } }, { capture: true, passive: true });

  let leaving = false; addEventListener('beforeunload', () => { leaving = true; setTimeout(() => { leaving = false; }, 2500); });
  // Going back brings a page out of memory the way it was left
  addEventListener('pageshow', () => { leaving = false; window.__aliceOld = undefined; });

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

  /** The page as lines, the way it reads from top to bottom, and the controls in them. */
  const scan = full => {
    let count = 0; const offs = new Map();
    const out = [], H = innerHeight, V = innerWidth, pops = J.pops(); let buf = '', size = 0, most = 9000, inside = null; const seen = new Set(), told = new Set();
    const flush = () => { const t = once(clean(buf)); buf = ''; if (t) { out.push(t.slice(0, 600)); size += t.length; } };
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
        const what = n.isContentEditable || n.tagName === 'TEXTAREA' ? 'textbox' : n.getAttribute('role') || { A: 'link', BUTTON: 'button', SELECT: 'select', INPUT: n.type || 'input' }[n.tagName] || 'control';
        const name = label(n), dead = n.disabled || n.getAttribute('aria-disabled') === 'true'; let s = `[${id}] ${what} ${name}`;
        if (dead) { const k = kind(name), c = (offs.get(k) || 0) + 1; offs.set(k, c); if (c > 2) return; s += ' (can\'t be pressed)'; }
        // What a card says besides its name, such as the price
        if (n.hasAttribute('aria-label') || n.hasAttribute('aria-labelledby')) { const has = name.toLowerCase(), more = clean(n.innerText).split(' ').filter(w => !has.includes(w.toLowerCase())); if (more.length > 1) s += ' | ' + more.join(' ').slice(0, 130); }
        if (editable(n)) s += secret(n) ? ' (off limits)' : ` = "${value(n).slice(0, 200)}"`;
        if (n.tagName === 'SELECT') s += ` = "${n.selectedOptions[0]?.text || ''}"`;
        if (n.checked || n.getAttribute('aria-checked') === 'true' || n.getAttribute('aria-pressed') === 'true' || n.getAttribute('aria-selected') === 'true') s += ' (on)';
        s = once(s); out.push(s); size += s.length; return;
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
    return { lines: out, told, at: location.origin + location.pathname };
  };
  // What she was last told about this page, and what it looks like since
  let look = null, latest = null;
  const whole = (now, full) => {
    const out = [...now.lines], told = now.told;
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
    return `${document.title} | ${location.href}\n${out.join('\n')}`;
  };
  J.read = (full, from) => {
    if (from && !refs.length) base = from;
    look = scan(full); latest = null; return { text: whole(look, full), top: base + refs.length };
  };

  // MARK: noticing what a step did
  const ID = /^\[(\d+)\] /, OPT = '[role=option],[role=menuitem],[role=menuitemradio],[role=menuitemcheckbox],[role=treeitem]', IN = '[role=listbox],[role=menu],[role=dialog],[role=alertdialog],dialog';
  let was = null; const ticking = new Set();
  // The same line apart from its numbers and days. Sixty days of a calendar that all changed the same way are one thing, not sixty
  const kind = l => l.replace(ID, '').replace(/\b(mon|tues|wednes|thurs|fri|satur|sun)day\b|\b(january|february|march|april|may|june|july|august|september|october|november|december)\b|\d+/gi, '#');
  const named = e => plain(label(e) || e.innerText);
  // Parts of a page that say themselves that they are still loading. Some pages keep a few of them for good, and those don't count.
  let always = 0;
  const loading = () => [...document.querySelectorAll('[aria-busy=true],[class*=skeleton i],[class*=shimmer i],[class*=spinner i],[data-testid*=skeleton i]')].filter(e => { const r = e.getBoundingClientRect(); return r.width * r.height > 2000 && r.bottom > 0 && r.top < innerHeight && visible(e); }).length;
  /** A page that has just come up: until there is something to read, no part of it is still loading, and it holds still for a moment. */
  const arrive = async () => {
    let last = '', since = performance.now();
    for (const t0 = since; ;) {
      await sleep(50); const t = performance.now(), there = (document.body?.innerText || '').length > 400 || document.readyState === 'complete' && t - t0 > 600, now = there && loading() <= always ? says(scan()) : '';
      if (now !== last) { last = now; since = t; }
      if (now && t - since > 140 || t - t0 > 3200) break;
    }
    always = Math.max(always, loading());
  };
  /** What the page says, without what moves by itself. */
  const says = p => p.at + '\n' + p.lines.filter(l => ID.test(l) || !ticking.has(kind(l))).join('\n');
  /** Right before a step: what is there now, so that it is clear afterwards what is new. */
  const start = el => {
    const now = scan(), old = latest || look;
    // What has changed since the last step without anyone doing anything is a clock, a counter, a banner. It says nothing about a step.
    if (old) {
      const had = new Set(old.lines), has = new Set(now.lines), left = new Set(old.lines.filter(l => !has.has(l)).map(kind));
      for (const l of now.lines) if (!had.has(l) && !ID.test(l) && kind(l).includes('#') && left.has(kind(l))) ticking.add(kind(l));
    }
    was = { had: new Set([...document.querySelectorAll(CTRL)].filter(visible)), names: new Set([...now.told].map(named)), top: base + refs.length, pops: new Set(J.pops()), at: now.at, hidden: document.hidden, said: says(now),
      suggests: !!el && editable(el) && (isSearch(el) || el.matches('[role=combobox],[aria-autocomplete],[aria-controls],[aria-expanded],[list]') || /\b(where|city|address|destination|location|to|recipients?|from|going)\b/i.test(label(el))) };
  };
  /** Looks until what a step set off can be read and stays as it is for a moment. Things may still be sliding into place by then. */
  const settle = async (first, most) => {
    let last = '', since = 0;
    for (const t0 = performance.now(); ;) {
      await sleep(35); const t = performance.now();
      if (leaving) { if (t - t0 > 5000) return; continue; }      // on its way to another page, and this one is gone in a moment
      const now = says(scan()), busy = loading() > always; if (now !== last || busy) { last = now; since = t; }
      if (t - t0 > (busy ? most + 1600 : most) || !busy && (now === was.said ? t - t0 > first : t - since > 80)) { always = Math.max(always, loading()); return; }
    }
  };
  const few = lines => {
    const n = new Map(), out = [];
    for (const l of lines) { const k = kind(l), c = (n.get(k) || 0) + 1; n.set(k, c); if (c < 4 || / \(on\)$|\bselected\b/i.test(l)) out.push(l); }
    const left = [...n.values()].reduce((a, c) => a + Math.max(0, c - 3), 0); return left > 0 ? [...out, `(and ${left} more that changed the same way)`] : out;
  };
  /** What is different from the last time she looked. The whole page only when it really is another one. */
  const differ = now => {
    if (!look || look.at !== now.at) return { all: true, text: whole(now) };
    const n = new Map(), ids = new Set(); for (const l of look.lines) { n.set(l, (n.get(l) || 0) + 1); const m = l.match(ID); if (m) ids.add(m[1]); }
    const fresh = [], changed = []; let kept = 0;
    for (const l of now.lines) { const c = n.get(l); if (c) { n.set(l, c - 1); kept++; continue; } if (!ID.test(l) && ticking.has(kind(l))) continue; const m = l.match(ID); (m && ids.has(m[1]) ? changed : fresh).push(l); }
    if (now.lines.length > 12 && kept < now.lines.length * .35) return { all: true, text: whole(now) };
    const parts = []; if (fresh.length) parts.push('New on the page:\n' + fresh.join('\n').slice(0, 5000)); if (changed.length) parts.push('Changed:\n' + few(changed).join('\n').slice(0, 1800));
    const lost = [...n].filter(([l, c]) => c > 0 && !ticking.has(kind(l))).map(([l]) => l.replace(ID, ''));
    if (!parts.length && lost.length) parts.push('Gone from the page: ' + lost.slice(0, 4).join(' \u00b7 ').slice(0, 200));
    return { same: !parts.length, text: parts.join('\n') };
  };
  // Buttons that lead on to something else, which can take a while to come
  const ONWARD = /\b(next|continue|proceed|check ?out|submit|sign in|log ?in|search|find|deliver|start|go)\b/i;
  /** After a step. `stop`: something came up that she hasn't seen, so whatever she planned next has to wait until she has looked. */
  const outcome = async (types, patient) => {
    const w = was; if (!w) return {};
    if (!patient || !w.on) await settle(patient ? 1400 : types ? 130 : 330, patient ? 2000 : 1000);
    const now = () => { const l = scan(), fresh = [...l.told].filter(e => !w.had.has(e) && nums.get(e) > w.top && !w.names.has(named(e))); return { l, fresh, opts: fresh.filter(e => e.matches(OPT) || e.closest(IN)) }; };
    let n = now();
    // Suggestions come from far away, and what was typed is only half of it without them
    if (types && w.suggests) for (let i = 0; i < 12 && !n.opts.length && n.fresh.length < 2; i++) { await sleep(90); n = now(); }
    const elsewhere = () => location.origin + location.pathname !== w.at, popped = () => J.pops().some(p => !w.pops.has(p));
    // It goes on as soon as there is something new to work with, however little changed until then
    if (patient && w.on) { for (const t0 = performance.now(); performance.now() - t0 < 4000 && (leaving || !n.fresh.length && !elsewhere() && !popped());) { await sleep(90); n = now(); } await settle(0, 1200); n = now(); }
    const moved = elsewhere();
    if (moved) { await arrive(); n = now(); }
    if (document.hidden && !w.hidden) return { moved: true };
    const h = J.human(); if (h) return { human: h };
    const d = differ(n.l), up = popped(); latest = n.l;
    return { news: d.text, same: !!d.same, wait: !patient && !!w.on && !n.fresh.length && !moved && !up, stop: moved || d.all || up || n.opts.length > 0 || n.fresh.length > 2, top: base + refs.length };
  };
  /** Nothing had changed yet. Some things take a moment. */
  J.later = () => outcome(false, true);

  const shows = t => { t = t.toLowerCase(); return scan().lines.some(l => l.toLowerCase().includes(t)); };
  /** The same button several times: a guest counter up to four, a calendar until the right month is there. */
  const again = async a => {
    let el = refs[a.ref - base - 1]; if (!el || J.risk(el)) return;
    const name = label(el), here = location.pathname;
    for (let i = 1, n = a.until ? 36 : Math.min(a.times, 20); i < n; i++) {
      // The next press counts only once the one before has done something
      for (let k = 0; k < 7; k++) { const old = was && was.last || was?.said; await sleep(60); if (a.until && shows(a.until)) return; const now = says(scan()); if (was) was.last = now; if (!a.until && now !== old) break; }
      if (!el.isConnected) el = [...document.querySelectorAll(CTRL)].find(e => label(e) === name && visible(e));
      if (!el || el.disabled || el.getAttribute('aria-disabled') === 'true' || leaving || location.pathname !== here) return;
      J.fire(el);
    }
  };
  J.act = async a => {
    turn++; touched++; acting = true; if (a.seen && latest) look = latest; was = null;
    if (a.action === 'click' && a.until && shows(a.until)) { acting = false; return { news: `"${a.until}" is there already, so nothing was pressed.`, top: base + refs.length }; }
    try { const r = await act(a); if (a.action === 'click' && a.ref && !r.confirm && !r.human && (a.until || a.times > 1)) await again(a); return r.confirm || r.human || !was ? r : { ...r, ...await outcome(a.action === 'type' && !a.enter) }; } finally { acting = false; }
  };
  const act = async a => {
    const h = J.human(); if (h) return { human: h };
    let el = a.ref ? refs[a.ref - base - 1] : a.nth ? J.nth(a.nth) : document.activeElement;
    if (a.ref && !el?.isConnected) throw Error(`Control [${a.ref}] isn't on this page anymore. Use the numbers of the page as it is now.`);
    if (a.nth && !el) throw Error('It is not clear which list they mean.');
    const then = { cmd: 'page.act', args: a };
    if (a.action === 'click') {
      // A row that is only there to hold one link: the link is what one would press
      if (!el.matches('a,button,input,select,textarea,summary,label')) { const l = [...el.querySelectorAll('a[href]')].filter(visible); if (l.length === 1 && !el.querySelector('button,input,select')) el = l[0]; }
      if (J.risk(el)) { const g = J.gate(el, '', then, a.approved); if (g) return g; }
      const link = el.closest('a[target]'); if (link) link.target = '_self';      // one tab
      const on = !/\b(add|save|like|follow)\b/i.test(label(el)) && (J.risk(el) || ONWARD.test(label(el)));
      await aim(el); start(el); was.on = on; J.fire(el);
    } else if (a.action === 'type') {
      if (!editable(el)) throw Error('That is not a text field.');
      await aim(el); start(el);
      if (!isSearch(el) && document.activeElement !== el) J.fire(el, true);      // a click opens what belongs to the field, such as places to choose from
      el = await typeOut(el, a.text || '');
      if (a.enter) return act({ action: 'key', text: 'Enter', ref: num(el) });
    } else if (a.action === 'key') {
      const k = { enter: 'Enter', escape: 'Escape', esc: 'Escape', tab: 'Tab', arrowup: 'ArrowUp', arrowdown: 'ArrowDown', pageup: 'PageUp', pagedown: 'PageDown' }[(a.text || '').toLowerCase()];
      if (!k) throw Error('That key is not allowed.');
      if (!was) start(el);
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
      await aim(el); start(el);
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
