import AppKit
import SwiftUI

/// Encore's menu bar item: the mark, and a ring around it that fills as downloads come in.
@MainActor
final class StatusItem: NSObject, NSMenuDelegate {
    static let shared = StatusItem()
    private var item: NSStatusItem?
    private var shown = -1

    private var queue: DownloadQueue { AppModel.shared.queue }

    func update() {
        let wanted = UserDefaults.standard.bool(forKey: Pref.menuBar)
        if wanted, item == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.toolTip = "Encore"
            item.button?.setAccessibilityLabel("Encore")
            let menu = NSMenu()
            menu.delegate = self
            item.menu = menu
            self.item = item
            shown = -1
            refresh()
        } else if !wanted, let item {
            NSStatusBar.system.removeStatusItem(item)
            self.item = nil
        }
    }

    func refresh() {
        guard let button = item?.button else { return }
        let step = queue.overall.map { Int($0 * 40) } ?? -2
        guard step != shown else { return }
        shown = step
        button.image = Self.icon(queue.overall)
    }

    static func icon(_ progress: Double?) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { bounds in
            let ring = bounds.insetBy(dx: 1.8, dy: 1.8)
            let center = NSPoint(x: bounds.midX, y: bounds.midY)
            if let progress {
                let circle = NSBezierPath(ovalIn: ring)
                circle.lineWidth = 1.5
                NSColor.black.withAlphaComponent(0.32).setStroke()
                circle.stroke()
                let arc = NSBezierPath()
                arc.appendArc(withCenter: center, radius: ring.width / 2, startAngle: 90, endAngle: 90 - 360 * max(0.02, progress), clockwise: true)
                arc.lineWidth = 1.9
                arc.lineCapStyle = .round
                NSColor.black.setStroke()
                arc.stroke()
            }
            // The mark's own shape. At this size the E needs all the room, so it stands alone when nothing runs.
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            context.translateBy(x: 0, y: bounds.height)
            context.scaleBy(x: 1, y: -1)
            let side: CGFloat = progress == nil ? 15.4 : 9.2
            let shape = PlayShape(isE: progress == nil).path(in: CGRect(x: center.x - side * (progress == nil ? 0.43 : 0.36), y: center.y - side / 2, width: side, height: side))
            context.addPath(shape.cgPath)
            context.setFillColor(NSColor.black.cgColor)
            context.fillPath()
            context.restoreGState()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Encore"
        return image
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let quick = add(menu, "Download Copied Link", #selector(downloadCopied))
        if GlobalShortcut.shared.isOn {
            quick.keyEquivalent = "e"
            quick.keyEquivalentModifierMask = [.command, .option]
        }
        add(menu, "Open Encore", #selector(open))
        menu.addItem(.separator())

        let running = queue.unfinished
        if running.isEmpty {
            let none = NSMenuItem(title: queue.isPaused ? "Downloads are paused" : "Nothing downloading", action: nil, keyEquivalent: "")
            none.isEnabled = false
            menu.addItem(none)
        }
        for download in running.prefix(6) {
            let title = download.request.title
            let short = title.count > 38 ? String(title.prefix(37)) + "…" : title
            let percent = download.phase.isRunning ? "  \(Int(download.fraction * 100))%" : ""
            add(menu, short + percent, #selector(openDownloads))
        }
        if running.count > 6 { add(menu, "And \(running.count - 6) more", #selector(openDownloads)) }
        if queue.isBusy {
            add(menu, "Pause All", #selector(pauseAll))
        } else if queue.isPaused {
            add(menu, "Resume All", #selector(resumeAll))
        }

        let saved = AppModel.shared.history.items.prefix(4)
        if !saved.isEmpty {
            menu.addItem(.separator())
            for entry in saved {
                let short = entry.title.count > 42 ? String(entry.title.prefix(41)) + "…" : entry.title
                let line = add(menu, short, #selector(reveal(_:)))
                line.representedObject = entry
                line.image = NSImage(systemSymbolName: "folder", accessibilityDescription: "Show in Finder")
            }
        }
        menu.addItem(.separator())
        if AppModel.shared.updater.hasNews, let release = AppModel.shared.updater.release { add(menu, "Install Encore \(release.name) and Reopen", #selector(installUpdate)) }
        add(menu, "Settings…", #selector(settings))
        add(menu, "Quit Encore", #selector(quit))
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return item
    }

    @objc private func downloadCopied() { AppDelegate.shared?.quickDownload() }
    @objc private func open() { AppDelegate.shared?.showMain() }
    @objc private func openDownloads() { AppDelegate.shared?.showMain(.downloads) }
    @objc private func pauseAll() { queue.pauseAll() }
    @objc private func resumeAll() { queue.resumeAll() }
    @objc private func installUpdate() { AppModel.shared.installUpdate() }
    @objc private func settings() { SettingsWindow.shared.show() }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func reveal(_ sender: NSMenuItem) {
        if let entry = sender.representedObject as? HistoryItem { AppModel.shared.reveal(entry) }
    }
}
