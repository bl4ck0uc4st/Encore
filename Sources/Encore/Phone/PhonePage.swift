import AppKit
import Foundation

/// The page Encore shows on the phone. Everything it needs is inside, so the phone asks nobody else.
enum PhonePage {
    /// - Parameters:
    ///   - base: The path in front of everything, "/secret/".
    ///   - mac: The name people gave this Mac.
    ///   - other: This Mac's second address, for when the first one stops working.
    static func html(base: String, mac: String, other: String?, nonce: String) -> String {
        let cloth = Gel.velvet.cloth, lit = Gel.velvet.lit
        let parts = [
            "nonce": nonce, "base": escape(base), "mac": escape(mac), "other": escape(other ?? ""),
            "cloth-top": curtain(cloth, drop: 0), "cloth-low": curtain(cloth, drop: 1),
            "lit-top": curtain(lit, drop: 0), "lit-low": curtain(lit, drop: 1),
        ]
        return parts.reduce(template) { $0.replacingOccurrences(of: "{{\($1.key)}}", with: $1.value) }
    }

    /// Scripts and styles only from the page itself, pictures and answers only from this Mac, nothing else at all.
    static func policy(nonce: String) -> String {
        "default-src 'none'; script-src 'nonce-\(nonce)'; style-src 'nonce-\(nonce)'; img-src 'self'; connect-src 'self'; "
            + "manifest-src 'self'; form-action 'none'; base-uri 'none'; frame-ancestors 'none'"
    }

    static func manifest(base: String) -> [String: Any] {
        ["name": "Encore", "short_name": "Encore", "id": base, "start_url": base, "scope": base, "display": "standalone",
         "background_color": "#300711", "theme_color": "#300711",
         "icons": [["src": base + "icon.png", "sizes": "512x512", "type": "image/png", "purpose": "any"]]]
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "'", with: "&#39;")
    }

    /// The app's own velvet as a row of colour stops. `drop` is how far down the cloth it is cut,
    /// because the folds sway a little on their way to the floor.
    static func curtain(_ stops: Gel.Ramp, drop: Double, folds: Double = 7, samples: Int = 84) -> String {
        let points = (0...samples).map { step -> String in
            let place = Double(step) / Double(samples)
            var fold = place * folds
            fold += 0.16 * sin(drop * 2.4 + fold * 0.9) * (0.35 + drop) + 0.13 * sin(fold * 2.1 + 0.6) + 0.05 * sin(fold * 5.3)
            let phase = fold - fold.rounded(.down)
            let depth = 0.9 + 0.12 * sin(fold * 0.73 + 1.3)
            let upper = stops.firstIndex { $0.at >= phase } ?? stops.count - 1
            let lower = max(0, upper - 1)
            let mix = min(1, max(0, (phase - stops[lower].at) / max(0.0001, stops[upper].at - stops[lower].at)))
            func part(_ shift: UInt32) -> Int {
                let from = Double(stops[lower].hex >> shift & 255), to = Double(stops[upper].hex >> shift & 255)
                return Int(min(255, max(0, (from + (to - from) * mix) * depth)))
            }
            return String(format: "#%02x%02x%02x %.1f%%", part(16), part(8), part(0), place * 100)
        }
        return "linear-gradient(90deg,\(points.joined(separator: ",")))"
    }

    /// The app icon without its rounded corners, because phones cut their own.
    static func icon(from file: URL? = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"), side: Int = 512) -> Data? {
        guard let picture = file.flatMap(NSImage.init(contentsOf:)) ?? NSImage(named: NSImage.applicationIconName) else { return nil }
        // The middle of the icon is curtain and spotlight from edge to edge.
        let whole = CGFloat(side) / 0.69, shift = (CGFloat(side) - whole) / 2
        return draw(width: side, height: side, type: .png) { picture.draw(in: NSRect(x: shift, y: shift, width: whole, height: whole)) }
    }

    /// A picture small enough to send around the house in no time.
    static func thumbnail(_ image: NSImage, longest: CGFloat = 800) -> Data? {
        // The size in points depends on what the file says about printing, so the pixels count.
        let width = CGFloat(image.representations.map(\.pixelsWide).max() ?? 0), height = CGFloat(image.representations.map(\.pixelsHigh).max() ?? 0)
        guard width > 0, height > 0 else { return nil }
        let scale = min(1, longest / max(width, height))
        let size = NSSize(width: max(1, (width * scale).rounded()), height: max(1, (height * scale).rounded()))
        return draw(width: Int(size.width), height: Int(size.height), type: .jpeg) { image.draw(in: NSRect(origin: .zero, size: size)) }
    }

    private static func draw(width: Int, height: Int, type: NSBitmapImageRep.FileType, _ paint: () -> Void) -> Data? {
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
                                            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        paint()
        context.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.representation(using: type, properties: type == .jpeg ? [.compressionFactor: 0.82] : [:])
    }

    // MARK: The page itself

    private static let template = #"""
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta name="color-scheme" content="light dark">
<meta name="theme-color" content="#300711">
<meta name="referrer" content="same-origin">
<meta name="robots" content="noindex">
<meta name="format-detection" content="telephone=no">
<meta name="mobile-web-app-capable" content="yes">
<meta name="apple-mobile-web-app-capable" content="yes">
<meta name="apple-mobile-web-app-title" content="Encore">
<meta name="apple-mobile-web-app-status-bar-style" content="black-translucent">
<title>Encore</title>
<link rel="manifest" href="{{base}}app.webmanifest">
<link rel="apple-touch-icon" href="{{base}}icon.png">
<link rel="icon" type="image/png" href="{{base}}icon.png">
<style nonce="{{nonce}}">
:root {
  color-scheme: light dark;
  --ground: #fff; --text: #1c1a1e; --quiet: #5f5963; --line: #dad4dc; --sunken: #f1eef2; --moving: #8a4b00; --warning: #9a5300; --good: #14713f;
  --ink: #33040f; --cream: #fff1e4; --amber: #ffc98a; --red: #d3203f;
  --poster: "sans-serif-condensed", system-ui, -apple-system, "Roboto Condensed", "Arial Narrow", sans-serif;
  --cloth-top: {{cloth-top}};
  --cloth-low: {{cloth-low}};
  --lit-top: {{lit-top}};
  --lit-low: {{lit-low}};
}
@media (prefers-color-scheme: dark) {
  :root { --ground: #1d1c1f; --text: #f5f2f5; --quiet: #c4bec3; --line: #46424a; --sunken: #2b282e; --moving: #ffc98a; --warning: #ffc069; --good: #69d28a }
}
* { box-sizing: border-box; margin: 0; padding: 0; -webkit-tap-highlight-color: transparent }
html { background: #300711; -webkit-text-size-adjust: 100%; text-size-adjust: 100% }
body { min-height: 100vh; min-height: 100dvh; background: var(--ground); color: var(--text); font: 16px/1.4 system-ui, -apple-system, "Segoe UI", Roboto, sans-serif }
button, input { font: inherit; color: inherit }
button { border: 0; cursor: pointer; touch-action: manipulation }
[hidden] { display: none !important }
.sr { position: absolute; width: 1px; height: 1px; overflow: hidden; clip-path: inset(50%); white-space: nowrap }

/* The stage: a dim curtain with one follow spot on it. */
.stage { --top: env(safe-area-inset-top, 0px); --r: min(205px, 52.5vw); --y: calc(var(--top) + var(--r) + 14px); position: relative; isolation: isolate; overflow: hidden; padding: calc(var(--top) + 78px) 20px 0; text-align: center; color: var(--ink) }
.stage > i { position: absolute; inset: 0; z-index: -1 }
.cloth, .light, .bare { background: var(--cloth-top) }
.cloth::after, .light::after, .bare::after { content: ""; position: absolute; inset: 0; background: var(--cloth-low); -webkit-mask-image: linear-gradient(transparent, #000); mask-image: linear-gradient(transparent, #000) }
.light, .bare.lit { background: var(--lit-top) }
.light::after, .bare.lit::after { background: var(--lit-low) }
.house { background: linear-gradient(rgba(0,0,0,.34), transparent 34%, transparent 62%, rgba(0,0,0,.4)), rgba(18,4,10,.6) }
.halo { background: radial-gradient(circle calc(var(--r) + 80px) at 50% var(--y), rgba(255,138,92,.56) 62%, rgba(255,138,92,.2) 82%, transparent) }
.light { -webkit-mask-image: radial-gradient(circle var(--r) at 50% var(--y), #000 calc(100% - 9px), transparent); mask-image: radial-gradient(circle var(--r) at 50% var(--y), #000 calc(100% - 9px), transparent) }
.light b { position: absolute; inset: 0; z-index: 1; background: radial-gradient(circle var(--r) at 50% var(--y), rgba(255,244,220,.88), rgba(255,240,208,.56) 50%, rgba(255,232,192,.2) 84%, transparent) }
.halo, .light { transition: opacity .6s ease }
.stage.sent .light b { animation: flash 1.1s ease-out }
@keyframes flash { 18% { background-color: rgba(255,250,236,.75) } to { background-color: transparent } }

h1 { font: 900 clamp(46px, 15.6vw, 66px)/.96 var(--poster); font-stretch: condensed; letter-spacing: -.012em; text-wrap: balance }
.to { margin-top: 5px; font-weight: 600; text-wrap: balance }
form { max-width: 400px; margin: 20px auto 0 }
.field { display: flex; align-items: center; height: 58px; padding: 0 7px 0 21px; border-radius: 29px; background: #fffdfa; box-shadow: 0 7px 20px rgba(40,4,10,.34) }
.field:focus-within { box-shadow: 0 0 0 3px var(--ink), 0 7px 20px rgba(40,4,10,.34) }
.field input { flex: 1; min-width: 0; height: 100%; margin-right: 10px; border: 0; outline: 0; background: none; color: var(--ink); font-size: 17px; font-weight: 500; appearance: none; -webkit-appearance: none; border-radius: 0; text-overflow: ellipsis }
.field input::placeholder { color: #7a5a61; opacity: 1; font-weight: 400 }
.field button { flex: none; height: 44px; min-width: 44px; padding: 0 17px; border-radius: 22px; background: rgba(51,4,15,.1); color: var(--ink); font-size: 16px; font-weight: 650 }
.row { display: flex; gap: 10px; margin-top: 12px }
fieldset { flex: 1.25; display: flex; min-width: 0; padding: 4px; border: 0; border-radius: 27px; background: rgba(51,4,15,.17) }
fieldset label { position: relative; flex: 1 }
fieldset input { position: absolute; inset: 0; width: 100%; height: 100%; opacity: 0 }
fieldset span { display: grid; place-items: center; height: 46px; border-radius: 23px; font-size: 17px; font-weight: 650; transition: background-color .15s, color .15s }
fieldset input:checked + span { background: var(--ink); color: var(--cream) }
.send { flex: 1; height: 54px; border-radius: 27px; background: var(--red); color: #fff; font-size: 17px; font-weight: 750; box-shadow: 0 5px 14px rgba(60,4,14,.4) }
.send:active, .field button:active { filter: brightness(.88) }
.send[aria-busy=true] { opacity: .72 }
:focus-visible, fieldset input:focus-visible + span { outline: 3px solid #fff; outline-offset: 2px }
.field input:focus-visible { outline: 0 }
.say { display: flex; align-items: center; justify-content: center; min-height: 84px; padding: 12px 0 14px }
.say p { max-width: 360px; padding: 9px 17px; border-radius: 20px; background: var(--cream); color: var(--ink); font-size: 15px; line-height: 1.32; font-weight: 600; text-wrap: balance }
.say p:empty { display: none }

/* The lights go out when the Mac doesn't answer. */
.out { color: var(--cream) }
.out .halo, .out .light { opacity: 0 }
.out h1 { font-size: clamp(42px, 13.4vw, 58px) }
.out .to { max-width: 320px; margin: 9px auto 0; font-weight: 500 }
.out fieldset { background: rgba(255,241,228,.18) }
.out fieldset input:checked + span { background: var(--cream); color: var(--ink) }
.out .say { display: none }
.again { display: flex; flex-wrap: wrap; justify-content: center; gap: 10px; padding: 18px 0 20px }
.again > * { display: inline-flex; align-items: center; height: 46px; padding: 0 20px; border-radius: 23px; background: var(--cream); color: var(--ink); font-weight: 650; text-decoration: none }
.again a { background: rgba(255,241,228,.18); color: var(--cream) }

main { max-width: 620px; margin: 0 auto; padding: 22px 20px calc(env(safe-area-inset-bottom, 0px) + 26px); overflow-x: hidden; overflow-x: clip }
h2 { font-size: 18px; font-weight: 750 }
.empty { margin-top: 4px; color: var(--quiet) }
ul { list-style: none }
.item { display: grid; grid-template-columns: 128px minmax(0, 1fr); align-items: center; gap: 14px; padding: 12px 0; border-bottom: 1px solid var(--line) }
.item.big { display: block; padding-bottom: 16px; scroll-margin: 18px }
.art { position: relative; aspect-ratio: 16 / 9; --at: 0% }
.glow { position: absolute; top: -14%; bottom: -14%; left: var(--at); width: 120px; margin-left: -60px; background: radial-gradient(closest-side, rgba(255,190,120,.62), transparent); opacity: 0; transition: left 1s linear, opacity .4s }
.film { position: absolute; inset: 0; overflow: hidden; border-radius: 10px; background: #2b272e }
.big .film { border-radius: 16px }
.film span { position: absolute; inset: 0 }
.film img { position: absolute; inset: 0; z-index: 1; width: 100%; height: 100%; object-fit: cover; opacity: 0; transition: opacity .5s }
.film img.here { opacity: 1 }
.dark { filter: saturate(.12) brightness(.4) }
.lit { clip-path: inset(0 calc(100% - var(--at)) 0 0); transition: clip-path 1s linear }
.edge { position: absolute; z-index: 2; top: 0; bottom: 0; left: var(--at); width: 44px; margin-left: -22px; background: linear-gradient(90deg, transparent, rgba(255,201,138,.62), transparent); opacity: 0; transition: left 1s linear, opacity .4s }
.edge::after { content: ""; position: absolute; top: 0; bottom: 0; left: 21px; width: 2px; background: #ffeed0 }
.working .edge, .working .glow, .reading .edge, .finishing .edge { opacity: 1 }
.saved .art, .opened .art, .finishing .art { --at: 100% }
.reading .edge, .finishing .edge { animation: look 1.7s ease-in-out infinite alternate }
@keyframes look { from { left: 4% } to { left: 96% } }
.words { min-width: 0 }
.big .words { padding: 13px 1px 0 }
h3 { font-size: 16px; line-height: 1.27; font-weight: 650; display: -webkit-box; -webkit-box-orient: vertical; -webkit-line-clamp: 2; overflow: hidden; overflow-wrap: anywhere }
.big h3 { font: 800 27px/1.06 var(--poster); font-stretch: condensed; letter-spacing: -.004em; text-wrap: balance; -webkit-line-clamp: 3; padding-bottom: 2px }
.note { margin-top: 3px; color: var(--quiet); font-size: 14px; line-height: 1.35; overflow-wrap: anywhere }
.state { margin-top: 3px; color: var(--quiet); font-size: 14px; line-height: 1.35; font-weight: 600; font-variant-numeric: tabular-nums }
.big .note, .big .state { min-height: 20px; font-size: 15px }
.working .state, .finishing .state, .reading .state { color: var(--moving) }
.failed .state { color: var(--warning) }
.saved .state { color: var(--good) }
.retry { height: 44px; margin-top: 9px; padding: 0 18px; border-radius: 22px; background: var(--sunken); color: var(--text); font-size: 15px; font-weight: 650 }

.tips { margin-top: 26px; border-radius: 16px; background: var(--sunken); overflow: hidden }
details + details { border-top: 1px solid var(--line) }
summary { display: flex; align-items: center; justify-content: space-between; min-height: 54px; padding: 8px 16px; font-weight: 600; cursor: pointer; list-style: none }
summary::-webkit-details-marker { display: none }
summary::after { content: ""; flex: none; width: 9px; height: 9px; margin: -4px 4px 0 12px; border: solid var(--quiet); border-width: 0 2px 2px 0; transform: rotate(45deg); transition: transform .2s }
[open] > summary::after { transform: rotate(-135deg); margin-top: 5px }
.tip { padding: 0 16px 17px; color: var(--quiet); font-size: 15px }
.tip b { color: var(--text); font-weight: 650 }
.tip ol { padding-left: 21px }
.tip li { padding: 3px 0 3px 3px }
.copy { display: flex; gap: 8px; margin: 8px 0 4px }
.copy input { flex: 1; min-width: 0; height: 46px; padding: 0 13px; border: 1px solid var(--line); border-radius: 12px; background: var(--ground); color: var(--text); font-size: 16px; appearance: none; -webkit-appearance: none }
.copy button { height: 46px; padding: 0 17px; border-radius: 23px; background: var(--ink); color: var(--cream); font-weight: 650 }
.foot { margin-top: 20px; color: var(--quiet); font-size: 14px; text-align: center; text-wrap: balance }

@media (prefers-color-scheme: dark) { .copy button { background: var(--cream); color: var(--ink) } }
@media (min-width: 560px) { .stage { --r: 226px } .item { grid-template-columns: 160px minmax(0, 1fr) } }
@media (prefers-reduced-motion: reduce) {
  *, *::before, *::after { transition: none !important; animation: none !important }
  .reading .edge, .finishing .edge { left: 50% }
}
</style>
</head>
<body data-base="{{base}}" data-mac="{{mac}}" data-other="{{other}}">
<header class="stage" id="stage">
  <i class="cloth" aria-hidden="true"></i><i class="house" aria-hidden="true"></i><i class="halo" aria-hidden="true"></i><i class="light" aria-hidden="true"><b></b></i>
  <h1 id="title">Send a link</h1>
  <p class="to" id="to">to {{mac}}</p>
  <form id="form" novalidate>
    <div class="field">
      <label class="sr" for="link">Link</label>
      <input id="link" name="link" type="text" inputmode="url" enterkeyhint="send" autocomplete="off" autocapitalize="off" autocorrect="off" spellcheck="false" placeholder="YouTube or Spotify link">
      <button type="button" id="paste">Paste</button>
    </div>
    <div class="row">
      <fieldset>
        <legend class="sr">Save as</legend>
        <label><input type="radio" name="kind" value="video" checked><span>Video</span></label>
        <label><input type="radio" name="kind" value="audio"><span>Audio</span></label>
      </fieldset>
      <button class="send" id="send">Send</button>
    </div>
  </form>
  <div class="say" role="status" aria-live="polite"><p id="say"></p></div>
  <div class="again" id="again" hidden><button type="button" id="retry">Try again</button><a id="other" hidden>Try another address</a></div>
</header>
<main>
  <section aria-labelledby="sent">
    <h2 id="sent">On your Mac</h2>
    <p class="empty" id="empty">Links you send show up here while they download.</p>
    <ul id="list"></ul>
    <p class="sr" id="news" aria-live="polite"></p>
  </section>
  <section class="tips" aria-label="Tips">
    <details id="home">
      <summary>Keep this on your Home Screen</summary>
      <div class="tip">
        <p class="apple">Tap <b>Share</b>, then <b>Add to Home Screen</b>. If you don't see Share, tap the three dots first.</p>
        <p class="android">Tap the three dots, then <b>Add to Home screen</b>.</p>
      </div>
    </details>
    <details class="apple">
      <summary>Send from the Share menu</summary>
      <div class="tip">
        <p>Make a shortcut once, then send links without opening this page.</p>
        <ol>
          <li>In the <b>Shortcuts</b> app, make a new shortcut and add <b>Get Contents of URL</b>.</li>
          <li>Paste this address into it. For sound only, end it with audio instead of video.
            <div class="copy"><input id="address" readonly aria-label="Address for the shortcut"><button type="button" id="copy">Copy</button></div></li>
          <li>Open its options. Set Method to <b>POST</b>, then add a Text field named <b>link</b> and choose <b>Shortcut Input</b> as its value.</li>
          <li>Tap the info button and turn on <b>Show in Share Sheet</b>.</li>
          <li>Name it Send to Encore.</li>
        </ol>
      </div>
    </details>
  </section>
  <p class="foot">Links go straight to your Mac over your own Wi-Fi. Encore has to be open there.</p>
</main>
<template id="row">
  <li class="item">
    <div class="art" role="progressbar" aria-valuemin="0" aria-valuemax="100">
      <i class="glow"></i>
      <div class="film"><span class="dark bare"><img alt=""></span><span class="lit bare"><img alt=""></span><i class="edge"></i></div>
    </div>
    <div class="words"><h3></h3><p class="note"></p><p class="state"></p><button type="button" class="retry" hidden>Try again</button></div>
  </li>
</template>
<script nonce="{{nonce}}">
(() => {
  'use strict';
  const { base, mac, other } = document.body.dataset;
  const get = id => document.getElementById(id);
  const stage = get('stage'), form = get('form'), field = get('link'), send = get('send'), paste = get('paste'), list = get('list');
  const moving = ['reading', 'waiting', 'working', 'finishing'];
  const rows = new Map();
  let timer = 0, isBusy = false, isOut = false, quiet = 0;

  // Phones

  const agent = navigator.userAgent, isApple = /iPhone|iPad|iPod/.test(agent) || (/Macintosh/.test(agent) && navigator.maxTouchPoints > 1), isAndroid = /Android/.test(agent);
  document.querySelectorAll('.apple').forEach(part => { part.hidden = isAndroid; });
  document.querySelectorAll('.android').forEach(part => { part.hidden = isApple; });
  if (navigator.standalone || matchMedia('(display-mode: standalone)').matches) get('home').hidden = true;
  get('address').value = location.origin + base + 'video';
  const memory = { read() { try { return localStorage.getItem('kind'); } catch { return null; } }, write(kind) { try { localStorage.setItem('kind', kind); } catch { } } };
  const kinds = [...form.elements.kind];
  const pick = kind => kinds.forEach(choice => { choice.checked = choice.value === kind; });
  if (memory.read() === 'audio') pick('audio');
  kinds.forEach(choice => choice.addEventListener('change', () => memory.write(choice.value)));

  // Talking to the Mac

  async function ask(path, question) {
    const patience = new AbortController(), alarm = setTimeout(() => patience.abort(), 8000);
    try {
      const answer = await fetch(base + path, {
        method: question ? 'POST' : 'GET', headers: question ? { 'Content-Type': 'application/json', 'X-Encore': '1' } : {},
        body: question ? JSON.stringify(question) : undefined, signal: patience.signal, cache: 'no-store', credentials: 'omit', redirect: 'error',
      });
      if (answer.status === 404) throw new Error('gone');
      return { ok: answer.ok, ...await answer.json() };
    } finally { clearTimeout(alarm); }
  }

  function say(text, stay) {
    clearTimeout(quiet);
    get('say').textContent = text;
    if (text && !stay) quiet = setTimeout(() => say(''), 5000);
  }

  function lights(on, why) {
    if (on !== isOut) return;
    isOut = !on;
    stage.classList.toggle('out', isOut);
    get('again').hidden = on;
    const isGone = why === 'gone';
    get('title').textContent = on ? 'Send a link' : isGone ? 'New code needed' : 'No answer';
    get('to').textContent = on ? 'to ' + mac : isGone ? 'This page has stopped working. Scan the new code in Encore on your Mac.'
      : 'Wake up your Mac, open Encore, and check that both are on the same Wi-Fi.';
    get('other').hidden = on || isGone || !other || other.startsWith(location.origin);
    if (isOut) say('');
  }
  if (other) get('other').href = other;

  async function refresh() {
    clearTimeout(timer);
    if (document.hidden) return;
    let wait = 3000;
    try {
      draw((await ask('status')).items);
      lights(true);
      wait = isBusy ? 1000 : 2500;
    } catch (error) {
      lights(false, error.message);
      // An old code never works again, so there's no point in asking on and on.
      if (error.message === 'gone') return;
    }
    clearTimeout(timer);
    if (!document.hidden) timer = setTimeout(refresh, wait);
  }

  // Sending

  const clean = text => text.replace(/\s+/g, ' ').trim();
  function changed() {
    paste.textContent = field.value ? 'Clear' : 'Paste';
    // Songs are always saved as sound, so the choice shows it.
    if (/music\.youtube\.com|spotify/i.test(field.value)) pick('audio'); else pick(memory.read() === 'audio' ? 'audio' : 'video');
  }
  field.addEventListener('input', changed);
  field.addEventListener('paste', event => {
    const text = event.clipboardData && event.clipboardData.getData('text');
    // A single line field would glue lines together, and with them the links.
    if (!text || !/[\r\n]/.test(text)) return;
    event.preventDefault();
    field.value = clean(text);
    changed();
  });
  paste.addEventListener('click', async () => {
    if (field.value) { field.value = ''; changed(); field.focus(); return; }
    try {
      field.value = clean(await navigator.clipboard.readText());
      changed();
    } catch {
      // Browsers only hand over the clipboard on pages with a certificate, which a Mac at home doesn't have.
      field.focus();
      say('Hold your finger on the field, then tap Paste.');
    }
  });
  form.addEventListener('submit', async event => {
    event.preventDefault();
    if (send.getAttribute('aria-busy') === 'true') return;
    const text = clean(field.value);
    if (!text) { field.focus(); say('Paste a link first.'); return; }
    if (text.length > 12000) { say('That\u2019s too much at once. Send fewer links.'); return; }
    send.setAttribute('aria-busy', 'true');
    send.textContent = 'Sending';
    try {
      const answer = await ask('send', { text, kind: form.elements.kind.value });
      lights(true);
      say(answer.message, !answer.ok);
      if (answer.ok) {
        field.value = '';
        field.blur();
        changed();
        stage.classList.remove('sent');
        void stage.offsetWidth;
        stage.classList.add('sent');
        if (answer.items) draw(answer.items);
        if (list.firstElementChild) list.firstElementChild.scrollIntoView({ behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth', block: 'nearest' });
      }
    } catch (error) { lights(false, error.message); }
    send.setAttribute('aria-busy', 'false');
    send.textContent = 'Send';
    refresh();
  });
  get('retry').addEventListener('click', refresh);
  get('copy').addEventListener('click', event => {
    get('address').select();
    get('address').setSelectionRange(0, 999);
    if (document.execCommand('copy')) event.target.textContent = 'Copied';
  });

  // The list

  function make() {
    const box = get('row').content.firstElementChild.cloneNode(true), part = name => box.querySelector(name);
    const row = { box, art: part('.art'), title: part('h3'), note: part('.note'), state: part('.state'), retry: part('.retry'), pictures: [...box.querySelectorAll('img')], id: '', was: '' };
    row.pictures.forEach(picture => {
      picture.addEventListener('load', () => picture.classList.add('here'));
      // The cloth behind it would show as a thin red line around the corners.
      picture.addEventListener('transitionend', () => picture.parentElement.classList.remove('bare'));
      // Without an address the next round tries again.
      picture.addEventListener('error', () => picture.removeAttribute('src'));
    });
    row.retry.addEventListener('click', async () => {
      row.retry.hidden = true;
      try { draw((await ask('again', { id: row.id })).items); } catch (error) { lights(false, error.message); }
      refresh();
    });
    return row;
  }

  function draw(items) {
    if (!items) return;
    isBusy = items.some(item => moving.includes(item.state));
    get('empty').hidden = items.length > 0;
    const now = new Set(items.map(item => item.id));
    for (const [id, row] of rows) if (!now.has(id)) { row.box.remove(); rows.delete(id); }
    items.forEach((item, index) => {
      const row = rows.get(item.id) || make();
      rows.set(item.id, row);
      row.id = item.id;
      row.box.className = 'item ' + item.state + (index === 0 ? ' big' : '');
      row.art.style.setProperty('--at', item.percent + '%');
      row.art.setAttribute('aria-valuenow', item.percent);
      row.art.setAttribute('aria-valuetext', item.line);
      row.art.setAttribute('aria-label', item.title);
      row.title.textContent = item.title;
      row.note.textContent = item.note;
      // The newest one keeps the line free, so nothing jumps when the details arrive.
      row.note.hidden = !item.note && index > 0;
      row.state.textContent = item.line;
      row.retry.hidden = !item.again;
      if (item.art) row.pictures.forEach(picture => { if (!picture.src) picture.src = base + item.art; });
      if (item.state === 'saved' && row.was && row.was !== 'saved') get('news').textContent = item.title + ' is saved on your Mac.';
      row.was = item.state;
      if (list.children[index] !== row.box) list.insertBefore(row.box, list.children[index] || null);
    });
  }

  document.addEventListener('visibilitychange', () => { if (document.hidden) clearTimeout(timer); else refresh(); });
  addEventListener('pageshow', refresh);
})();
</script>
</body>
</html>
"""#
}
