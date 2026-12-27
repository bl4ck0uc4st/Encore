import AppKit

/// The menu bar menus, built in code because there's no storyboard.
@MainActor
enum MainMenu {
    static func build(target: AppDelegate) -> NSMenu {
        let bar = NSMenu()
        bar.addItem(holder(appMenu(target), "Encore"))
        bar.addItem(holder(fileMenu(target), "File"))
        bar.addItem(holder(editMenu(), "Edit"))
        bar.addItem(holder(viewMenu(target), "View"))
        bar.addItem(holder(downloadsMenu(target), "Downloads"))
        let window = windowMenu()
        bar.addItem(holder(window, "Window"))
        NSApp.windowsMenu = window
        let help = NSMenu()
        help.addItem(item("Encore Help", #selector(AppDelegate.menuHelp(_:)), "?", target: target))
        bar.addItem(holder(help, "Help"))
        NSApp.helpMenu = help
        return bar
    }

    private static func holder(_ menu: NSMenu, _ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        menu.title = title
        item.submenu = menu
        return item
    }

    private static func item(_ title: String, _ action: Selector?, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = [.command],
                             target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.target = target
        return item
    }

    private static func appMenu(_ target: AppDelegate) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(item("About Encore", #selector(NSApplication.orderFrontStandardAboutPanel(_:))))
        menu.addItem(item("Check for Updates…", #selector(AppDelegate.menuUpdates(_:)), target: target))
        menu.addItem(.separator())
        menu.addItem(item("Settings…", #selector(AppDelegate.menuSettings(_:)), ",", target: target))
        menu.addItem(.separator())
        let services = NSMenu()
        let servicesItem = NSMenuItem(title: "Services", action: nil, keyEquivalent: "")
        servicesItem.submenu = services
        NSApp.servicesMenu = services
        menu.addItem(servicesItem)
        menu.addItem(.separator())
        menu.addItem(item("Hide Encore", #selector(NSApplication.hide(_:)), "h"))
        menu.addItem(item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]))
        menu.addItem(item("Show All", #selector(NSApplication.unhideAllApplications(_:))))
        menu.addItem(.separator())
        menu.addItem(item("Uninstall Encore…", #selector(AppDelegate.menuUninstall(_:)), target: target))
        menu.addItem(.separator())
        menu.addItem(item("Quit Encore", #selector(NSApplication.terminate(_:)), "q"))
        return menu
    }

    private static func fileMenu(_ target: AppDelegate) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(item("Search or Type a Link", #selector(AppDelegate.menuFocusLink(_:)), "l", target: target))
        menu.addItem(item("Open Copied Link", #selector(AppDelegate.menuPasteLink(_:)), "v", [.command, .shift], target: target))
        menu.addItem(item("Send from Your Phone…", #selector(AppDelegate.menuPhone(_:)), target: target))
        menu.addItem(.separator())
        menu.addItem(item("Show Videos Folder", #selector(AppDelegate.menuVideoFolder(_:)), "o", target: target))
        menu.addItem(item("Show Music Folder", #selector(AppDelegate.menuMusicFolder(_:)), "o", [.command, .shift], target: target))
        menu.addItem(.separator())
        menu.addItem(item("Close Window", #selector(NSWindow.performClose(_:)), "w"))
        return menu
    }

    private static func editMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(item("Undo", Selector(("undo:")), "z"))
        menu.addItem(item("Redo", Selector(("redo:")), "z", [.command, .shift]))
        menu.addItem(.separator())
        menu.addItem(item("Cut", #selector(NSText.cut(_:)), "x"))
        menu.addItem(item("Copy", #selector(NSText.copy(_:)), "c"))
        menu.addItem(item("Paste", #selector(NSText.paste(_:)), "v"))
        menu.addItem(item("Select All", #selector(NSText.selectAll(_:)), "a"))
        return menu
    }

    private static func viewMenu(_ target: AppDelegate) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(item("Home", #selector(AppDelegate.menuHome(_:)), "1", target: target))
        menu.addItem(item("Video", #selector(AppDelegate.menuVideo(_:)), "2", target: target))
        menu.addItem(item("Audio", #selector(AppDelegate.menuAudio(_:)), "3", target: target))
        menu.addItem(item("Trim", #selector(AppDelegate.menuTrim(_:)), "4", target: target))
        menu.addItem(item("Spotify", #selector(AppDelegate.menuSpotify(_:)), "5", target: target))
        menu.addItem(item("Instagram", #selector(AppDelegate.menuInstagram(_:)), "6", target: target))
        menu.addItem(item("Downloads", #selector(AppDelegate.menuDownloads(_:)), "7", target: target))
        menu.addItem(.separator())
        menu.addItem(item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]))
        return menu
    }

    private static func downloadsMenu(_ target: AppDelegate) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(item("Pause or Resume All", #selector(AppDelegate.menuPauseAll(_:)), ".", target: target))
        menu.addItem(item("Try Failed Ones Again", #selector(AppDelegate.menuRetryAll(_:)), "r", target: target))
        return menu
    }

    private static func windowMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"))
        menu.addItem(item("Zoom", #selector(NSWindow.performZoom(_:))))
        menu.addItem(.separator())
        menu.addItem(item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:))))
        return menu
    }
}
