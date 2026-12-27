import AppKit
import SwiftUI

/// The page Encore shows on the phone. Everything it needs is inside, so the phone asks nobody else.
enum PhonePage {
    /// - Parameters:
    ///   - base: The path in front of everything, "/secret/".
    ///   - mac: The name people gave this Mac.
    ///   - other: This Mac's second address, for when the first one stops working.
    static func html(base: String, mac: String, other: String?, nonce: String) -> String {
        let parts = ["nonce": nonce, "base": escape(base), "mac": escape(mac), "other": escape(other ?? "")]
        return parts.reduce(template) { $0.replacingOccurrences(of: "{{\($1.key)}}", with: $1.value) }
    }

    /// Scripts and styles only from the page itself, pictures and answers only from this Mac, nothing else at all.
    static func policy(nonce: String) -> String {
        "default-src 'none'; script-src 'nonce-\(nonce)'; style-src 'nonce-\(nonce)'; img-src 'self'; connect-src 'self'; "
            + "manifest-src 'self'; form-action 'none'; base-uri 'none'; frame-ancestors 'none'"
    }

    static func manifest(base: String) -> [String: Any] {
        ["name": "Encore", "short_name": "Encore", "id": base, "start_url": base, "scope": base, "display": "standalone",
         "background_color": "#140c30", "theme_color": "#140c30",
         "icons": [["src": base + "icon.png", "sizes": "512x512", "type": "image/png", "purpose": "any"]]]
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "'", with: "&#39;")
    }

    /// The app icon without its rounded corners, because phones cut their own.
    static func icon(side: Int = 512) -> Data? {
        draw(width: side, height: side, type: .png) {
            let area = NSRect(x: 0, y: 0, width: side, height: side)
            let sunset = NSGradient(colors: [Color(hex: 0xFF7A5C), Color(hex: 0xE7376A), Color(hex: 0xA5186B)].map { NSColor($0) }, atLocations: [0, 0.5, 1], colorSpace: .sRGB)
            sunset?.draw(in: area, angle: -52)
            guard let context = NSGraphicsContext.current?.cgContext else { return }
            // The mark is drawn from the top down.
            context.translateBy(x: 0, y: CGFloat(side))
            context.scaleBy(x: 1, y: -1)
            let height = CGFloat(side) * 0.66, place = CGRect(x: (CGFloat(side) - height * 1.06) / 2 + height * 0.01, y: (CGFloat(side) - height) / 2, width: height, height: height)
            context.setShadow(offset: CGSize(width: 0, height: -height * 0.01), blur: height * 0.03, color: CGColor(red: 0.35, green: 0.04, blue: 0.23, alpha: 0.35))
            for (shape, colour) in [(PlayShape(shift: 20), 0xFF8F5A), (PlayShape(shift: 10), 0xFFC27E), (PlayShape(isE: true), 0xFFFFFF)] as [(PlayShape, UInt32)] {
                context.addPath(shape.path(in: place).cgPath)
                context.setFillColor(NSColor(Color(hex: colour)).cgColor)
                context.fillPath()
            }
        }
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
<meta name="theme-color" content="#ffd7ae" media="(prefers-color-scheme: light)">
<meta name="theme-color" content="#140c30" media="(prefers-color-scheme: dark)">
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
  --desk: #faf7f9; --card: #fff; --text: #2a1631; --quiet: #6b5b73; --line: #ece4eb; --sunken: #f2ebf1; --main: #d3275a; --on-main: #fff;
  --soft: #fdeaf0; --soft-ink: #b81c4a; --warning: #b85408; --good: #0a7a4c; --ring: #f3a0b8;
  --top: #ffd7ae; --sky: linear-gradient(#ffd7ae, #ffb584 38%, #f79a80 66%, #d8708a); --ink: #2a1631; --sun: #ffeebd; --rings: #fff3d6; --far: #b9597f; --near: #7c3b72; --tree: #43204f;
}
@media (prefers-color-scheme: dark) {
  :root {
    --desk: #0f0b1d; --card: #1a1435; --text: #f6f1ff; --quiet: #bcb0d3; --line: #2d2549; --sunken: #261d45; --main: #ffb27c; --on-main: #35132a;
    --soft: #3a213f; --soft-ink: #ffc59b; --warning: #ffb876; --good: #6fe0a8; --ring: #8d5a5f;
    --top: #140c30; --sky: linear-gradient(#140c30, #2b1a58 42%, #5e3482 78%, #8a4580); --ink: #fff; --sun: #ffd9a0; --rings: #ffc79a; --far: #4a2f78; --near: #271a4b; --tree: #150d2c;
  }
}
* { box-sizing: border-box; margin: 0; padding: 0; -webkit-tap-highlight-color: transparent }
html { background: var(--top); -webkit-text-size-adjust: 100%; text-size-adjust: 100% }
body { min-height: 100vh; min-height: 100dvh; background: var(--desk); color: var(--text); font: 16px/1.4 system-ui, -apple-system, "Segoe UI", Roboto, sans-serif }
button, input { font: inherit; color: inherit }
button { border: 0; cursor: pointer; touch-action: manipulation }
/* A long press on a button is still a press. */
button, label, summary { -webkit-user-select: none; user-select: none; -webkit-touch-callout: none }
[hidden] { display: none !important }
.sr { position: absolute; width: 1px; height: 1px; overflow: hidden; clip-path: inset(50%); white-space: nowrap }

/* Safari paints the strip behind the clock in the colour of whatever is fixed right below it, if that's tall enough. */
.clock { position: fixed; z-index: 3; top: 0; left: 0; right: 0; height: 14px; background-color: var(--top) }
body:has(.out) .clock { background-color: #1b1233 }
@media (display-mode: standalone) { .clock { display: none } }

/* The valley from Encore's home page. It gets dark when the Mac doesn't answer. */
.stage { position: relative; isolation: isolate; overflow: hidden; padding: calc(env(safe-area-inset-top, 0px) + 20px) 20px 0; background: var(--sky); color: var(--ink) }
.stage > * { position: relative; max-width: 440px; margin-inline: auto }
.stage > .scene { position: absolute; z-index: -1; left: 50%; bottom: 0; width: max(100%, 520px); max-width: none; height: 230px; overflow: visible; transform: translateX(-50%) }
.scene .sun { transform-origin: 374px 92px }
.stage.sent .scene .sun { animation: swell 1.1s ease-out }
@keyframes swell { 25% { transform: scale(1.2) } }
.brand { display: flex; align-items: center; gap: 8px; font-size: 19px; font-weight: 750; letter-spacing: -.04em }
h1 { margin-top: 30px; font-size: clamp(38px, 11.5vw, 46px); line-height: 1.04; font-weight: 780; letter-spacing: -.045em; text-wrap: balance }
.to { margin-top: 5px; font-size: 17px; font-weight: 550; text-wrap: balance }
form { margin-top: 22px }
.field { display: flex; align-items: center; height: 58px; padding: 0 7px 0 18px; border-radius: 17px; background: var(--card); box-shadow: 0 8px 26px rgba(60,16,50,.2) }
.field:focus-within { box-shadow: 0 0 0 3px var(--ring), 0 8px 26px rgba(60,16,50,.2) }
.field input { flex: 1; min-width: 0; height: 100%; margin-right: 10px; border: 0; outline: 0; background: none; color: var(--text); font-size: 17px; font-weight: 500; appearance: none; -webkit-appearance: none; border-radius: 0; text-overflow: ellipsis }
.field input::placeholder { color: var(--quiet); opacity: 1; font-weight: 400 }
.field button { flex: none; height: 44px; min-width: 44px; padding: 0 16px; border-radius: 12px; background: var(--soft); color: var(--soft-ink); font-weight: 680 }
.row { display: flex; gap: 10px; margin-top: 11px }
fieldset { flex: 1.25; display: flex; gap: 3px; min-width: 0; padding: 4px; border: 0; border-radius: 16px; background: var(--card); box-shadow: 0 8px 26px rgba(60,16,50,.14) }
fieldset label { position: relative; flex: 1 }
fieldset input { position: absolute; inset: 0; width: 100%; height: 100%; opacity: 0 }
fieldset span { display: grid; place-items: center; height: 46px; border-radius: 12px; color: var(--quiet); font-size: 17px; font-weight: 650; transition: background-color .15s, color .15s }
fieldset input:checked + span { background: var(--soft); color: var(--soft-ink) }
.send { flex: 1; height: 54px; border-radius: 16px; background: var(--main); color: var(--on-main); font-size: 17px; font-weight: 760; box-shadow: 0 8px 22px rgba(120,10,50,.28) }
.send:active, .field button:active { filter: brightness(.9) }
.send[aria-busy=true] { opacity: .72 }
:focus-visible, fieldset input:focus-visible + span { outline: 3px solid var(--ring); outline-offset: 2px }
.field input:focus-visible { outline: 0 }
.say { display: flex; align-items: flex-start; min-height: 128px; padding-top: 12px }
.say p { padding: 9px 15px; border-radius: 13px; background: var(--card); color: var(--text); font-size: 15px; line-height: 1.32; font-weight: 600; text-wrap: balance; box-shadow: 0 4px 16px rgba(60,16,50,.14) }
.say p:empty { display: none }

.out { background: linear-gradient(#1b1233, #453064); color: #fff }
.out .sun { opacity: 0 }
.out .scene { opacity: .5 }
.out .say { display: none }
.again { display: flex; flex-wrap: wrap; gap: 10px; padding: 16px 0 96px }
.again > * { display: inline-flex; align-items: center; height: 46px; padding: 0 19px; border-radius: 14px; background: #ffb27c; color: #35132a; font-weight: 680; text-decoration: none }
.again a { background: rgba(255,255,255,.16); color: #fff }

main { max-width: 620px; margin: 0 auto; padding: 22px 20px calc(env(safe-area-inset-bottom, 0px) + 26px); overflow-x: hidden; overflow-x: clip }
h2 { font-size: 20px; font-weight: 750; letter-spacing: -.03em }
.empty { margin-top: 4px; color: var(--quiet) }
ul { list-style: none }
.item { display: grid; grid-template-columns: 128px minmax(0, 1fr); align-items: center; gap: 14px; padding: 12px 0; border-bottom: 1px solid var(--line) }
.item.big { display: block; padding-bottom: 16px; scroll-margin: 18px }
.art { position: relative; aspect-ratio: 16 / 9; --at: 0% }
.glow { position: absolute; top: -14%; bottom: -14%; left: var(--at); width: 120px; margin-left: -60px; background: radial-gradient(closest-side, rgba(255,150,90,.5), transparent); opacity: 0; transition: left 1s linear, opacity .4s }
.film { position: absolute; inset: 0; overflow: hidden; border-radius: 12px; background: var(--sunken) }
.big .film { border-radius: 18px }
.film span { position: absolute; inset: 0 }
.film img { position: absolute; inset: 0; z-index: 1; width: 100%; height: 100%; object-fit: cover; opacity: 0; transition: opacity .5s }
.film img.here { opacity: 1 }
.bare.dark { background: var(--line) }
.bare.lit { background: linear-gradient(90deg, #ff9b57, #f0486a) }
.dark { filter: saturate(.25) brightness(.55) }
.bare.dark { filter: none }
.lit { clip-path: inset(0 calc(100% - var(--at)) 0 0); transition: clip-path 1s linear }
.edge { position: absolute; z-index: 2; top: 0; bottom: 0; left: var(--at); width: 44px; margin-left: -22px; background: linear-gradient(90deg, transparent, rgba(255,178,124,.7), transparent); opacity: 0; transition: left 1s linear, opacity .4s }
.edge::after { content: ""; position: absolute; top: 0; bottom: 0; left: 21px; width: 3px; background: #fff }
.working .edge, .working .glow, .reading .edge, .finishing .edge { opacity: 1 }
.saved .art, .opened .art, .finishing .art { --at: 100% }
.reading .edge, .finishing .edge { animation: look 1.7s ease-in-out infinite alternate }
@keyframes look { from { left: 4% } to { left: 96% } }
.words { min-width: 0 }
.big .words { padding: 13px 1px 0 }
h3 { font-size: 16px; line-height: 1.27; font-weight: 650; display: -webkit-box; -webkit-box-orient: vertical; -webkit-line-clamp: 2; overflow: hidden; overflow-wrap: anywhere }
.big h3 { font-size: 21px; line-height: 1.18; font-weight: 750; letter-spacing: -.03em; text-wrap: balance; -webkit-line-clamp: 3; padding-bottom: 2px }
.note { margin-top: 3px; color: var(--quiet); font-size: 14px; line-height: 1.35; overflow-wrap: anywhere }
.state { margin-top: 3px; color: var(--quiet); font-size: 14px; line-height: 1.35; font-weight: 600; font-variant-numeric: tabular-nums }
.big .note, .big .state { min-height: 20px; font-size: 15px }
.working .state, .finishing .state, .reading .state { color: var(--soft-ink) }
.failed .state { color: var(--warning) }
.saved .state { color: var(--good) }
.retry { height: 44px; margin-top: 9px; padding: 0 17px; border-radius: 12px; background: var(--soft); color: var(--soft-ink); font-size: 15px; font-weight: 680 }
.picker-icon { display: none }
.item.picker { grid-template-columns: 44px minmax(0, 1fr); gap: 11px; padding: 16px 0 }
.picker .art { aspect-ratio: 1 }
.picker .picker-icon { display: block; position: absolute; inset: 9px; color: #391228 }
.picker .words { display: grid; grid-template-columns: minmax(0, 1fr) auto; align-items: center; column-gap: 8px }
.picker .state { display: none }
.picker .note { margin-top: 1px }
.picker .retry { grid-column: 2; grid-row: 1 / 3; margin: 0; padding: 0 12px; font-size: 14px }
@media (max-width: 360px) { .picker .words { display: block } .picker .retry { margin: 7px 0 0 } }

.tips { margin-top: 26px; border: 1px solid var(--line); border-radius: 18px; background: var(--card); overflow: hidden }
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
.copy input { flex: 1; min-width: 0; height: 46px; padding: 0 13px; border: 1px solid var(--line); border-radius: 12px; background: var(--desk); color: var(--text); font-size: 16px; appearance: none; -webkit-appearance: none }
.copy button { height: 46px; padding: 0 17px; border-radius: 12px; background: var(--main); color: var(--on-main); font-weight: 680 }
.foot { margin-top: 20px; color: var(--quiet); font-size: 14px; text-align: center; text-wrap: balance }

@media (min-width: 560px) { .item { grid-template-columns: 160px minmax(0, 1fr) } }
@media (prefers-reduced-motion: reduce) {
  *, *::before, *::after { transition: none !important; animation: none !important }
  .reading .edge, .finishing .edge { left: 50% }
}
</style>
</head>
<body data-base="{{base}}" data-mac="{{mac}}" data-other="{{other}}">
<div class="clock" id="clock"></div>
<header class="stage" id="stage">
  <svg class="scene" viewBox="0 0 520 230" preserveAspectRatio="xMidYMax slice" aria-hidden="true"><g class="sun"><circle cx="374" cy="92" r="44" fill="var(--sun)"/><g fill="none" stroke="var(--rings)" stroke-width="1.4"><circle cx="374" cy="92" r="55" opacity=".7"/><circle cx="374" cy="92" r="67" opacity=".5"/><circle cx="374" cy="92" r="80" opacity=".32"/><circle cx="374" cy="92" r="94" opacity=".18"/></g></g><path fill="var(--far)" d="M0 158C70 132 150 128 236 148S400 150 520 122V230H0Z"/><path fill="var(--near)" d="M0 192C90 168 180 176 274 190S430 188 520 172V230H0Z"/><path fill="var(--tree)" d="M18.0 112.0L13.1 131.1L15.8 127.8L8.8 149.8L14.0 144.4L6.1 164.3L12.8 160.9L3.1 182.2L11.5 177.5L-2.2 198.9L9.1 194.0L-3.5 214.5L8.5 210.5L-8.3 230.7L6.4 227.1L29.6 227.1L42.9 230.7L27.5 210.5L37.9 214.5L26.9 194.0L37.7 198.9L24.5 177.5L32.6 182.2L23.2 160.9L29.3 164.3L22.0 144.4L26.8 149.8L20.2 127.8L23.3 131.1L18.0 112.0ZM52.0 140.0L48.2 156.3L50.3 152.1L45.2 167.9L49.0 164.8L42.2 181.0L47.7 177.5L39.4 193.2L46.5 190.2L36.9 206.5L45.4 202.9L33.9 218.8L44.0 215.5L33.4 231.2L43.8 228.2L60.2 228.2L69.2 231.2L60.0 215.5L70.9 218.8L58.6 202.9L66.4 206.5L57.5 190.2L64.3 193.2L56.3 177.5L62.5 181.0L55.0 164.8L59.0 167.9L53.7 152.1L55.7 156.3L52.0 140.0ZM82.0 166.0L79.3 177.2L80.8 174.7L77.1 186.2L79.8 183.8L75.4 194.8L79.1 192.9L72.9 203.8L78.0 202.0L71.5 213.5L77.4 211.1L69.0 223.1L76.3 220.2L68.4 232.1L76.0 229.3L88.0 229.3L96.4 232.1L87.7 220.2L95.2 223.1L86.6 211.1L92.4 213.5L86.0 202.0L90.9 203.8L84.9 192.9L88.3 194.8L84.2 183.8L86.9 186.2L83.2 174.7L84.6 177.2L82.0 166.0ZM498.0 104.0L492.8 124.6L495.7 120.9L488.9 144.0L494.0 138.5L485.0 160.6L492.3 156.2L480.0 178.3L490.1 173.8L477.4 194.9L488.9 191.5L475.2 214.5L487.9 209.1L468.7 231.2L485.1 226.8L510.9 226.8L526.2 231.2L508.1 209.1L520.6 214.5L507.1 191.5L518.7 194.9L505.9 173.8L515.5 178.3L503.7 156.2L510.9 160.6L502.0 138.5L507.8 144.0L500.3 120.9L502.9 124.6L498.0 104.0ZM466.0 144.0L462.5 158.0L464.5 155.6L459.4 171.2L463.1 167.7L456.6 183.6L461.9 179.9L454.6 195.8L461.0 192.0L452.7 206.9L460.1 204.1L448.6 219.2L458.3 216.3L447.7 230.8L457.9 228.4L474.1 228.4L485.7 230.8L473.7 216.3L483.9 219.2L471.9 204.1L479.3 206.9L471.0 192.0L477.1 195.8L470.1 179.9L475.6 183.6L468.9 167.7L472.6 171.2L467.5 155.6L469.7 158.0L466.0 144.0Z"/></svg>
  <p class="brand"><svg width="28" height="26" viewBox="0 0 108 100" aria-hidden="true"><path d="M24.00 27.32A12.00 12.00 0 0 1 41.79 16.81L87.70 42.12A9.00 9.00 0 0 1 87.70 57.88L41.79 83.19A12.00 12.00 0 0 1 24.00 72.68Z" fill="#ffc57f"/><path d="M14.00 27.32A12.00 12.00 0 0 1 31.79 16.81L77.70 42.12A9.00 9.00 0 0 1 77.70 57.88L31.79 83.19A12.00 12.00 0 0 1 14.00 72.68Z" fill="#ff9152"/><path d="M4.00 27.32A12.00 12.00 0 0 1 21.79 16.81L45.49 29.87A2.60 2.60 0 0 1 44.24 34.75L29.00 34.75A3.00 3.00 0 0 0 26.00 37.75L26.00 39.25A3.00 3.00 0 0 0 29.00 42.25L67.27 42.25A2.60 2.60 0 0 1 68.53 42.57L74.97 46.12A4.42 4.42 0 0 1 74.97 53.88L68.53 57.43A2.60 2.60 0 0 1 67.27 57.75L29.00 57.75A3.00 3.00 0 0 0 26.00 60.75L26.00 62.25A3.00 3.00 0 0 0 29.00 65.25L44.24 65.25A2.60 2.60 0 0 1 45.49 70.13L21.79 83.19A12.00 12.00 0 0 1 4.00 72.68Z" fill="#d92f62"/></svg>Encore</p>
  <h1 id="title">Send a link</h1>
  <p class="to" id="to">to {{mac}}</p>
  <form id="form" novalidate>
    <div class="field">
      <label class="sr" for="link">Link</label>
      <input id="link" name="link" type="text" inputmode="url" enterkeyhint="send" autocomplete="off" autocapitalize="off" autocorrect="off" spellcheck="false" placeholder="YouTube, Instagram, Spotify">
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
      <svg class="picker-icon" aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round">
        <path d="M6 3h12"/><rect x="2.5" y="6.5" width="19" height="14" rx="3.5"/><path d="M10 10l6 3.5-6 3.5z" fill="currentColor" stroke="none"/>
      </svg>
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
      // The colour behind it would show as a thin line around the corners.
      picture.addEventListener('transitionend', () => picture.parentElement.classList.remove('bare'));
      // Without an address the next round tries again.
      picture.addEventListener('error', () => picture.removeAttribute('src'));
    });
    row.retry.addEventListener('click', async () => {
      row.retry.hidden = true;
      try {
        const answer = await ask('again', { id: row.id });
        draw(answer.items);
        if (answer.items?.some(item => item.id === row.id && item.state === 'opened')) {
          say('Opening ' + row.title.textContent + ' on your Mac.');
        }
      } catch (error) { lights(false, error.message); }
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
      const picker = item.state === 'opened' && item.again;
      row.box.className = 'item ' + item.state + (picker ? ' picker' : index === 0 ? ' big' : '');
      row.art.style.setProperty('--at', item.percent + '%');
      row.art.setAttribute('aria-valuenow', item.percent);
      row.art.setAttribute('aria-valuetext', item.line);
      row.art.setAttribute('aria-label', item.title);
      row.title.textContent = item.title;
      row.note.textContent = item.note;
      // The newest one keeps the line free, so nothing jumps when the details arrive.
      row.note.hidden = !item.note && index > 0;
      row.state.textContent = item.line;
      row.retry.textContent = item.state === 'opened' ? 'Open on Mac' : 'Try again';
      row.retry.setAttribute('aria-label', row.retry.textContent + ', ' + item.title);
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
