import AppKit
import SwiftUI

@main @MainActor final class LumaApp: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = LumaApp()
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
    let session = Session()
    var window: NSWindow!
    var statusItem: NSStatusItem?
    var observer: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let top = NSMenu()
        let appMenu = NSMenu()
        let appItem = NSMenuItem()
        top.addItem(appItem)
        appItem.submenu = appMenu
        appMenu.addItem(withTitle:L10n.menuAbout.text, action:#selector(about), keyEquivalent:"").target=self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle:L10n.menuHide.text,action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        appMenu.addItem(withTitle:L10n.menuQuit.text,action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let pane = NSMenu(title:L10n.menuWindow.text)
        let windowItem = NSMenuItem()
        top.addItem(windowItem); windowItem.submenu=pane
        pane.addItem(withTitle:L10n.menuMinimize.text,action:#selector(NSWindow.miniaturize(_:)),keyEquivalent:"m")
        pane.addItem(withTitle:L10n.menuClose.text,action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        NSApp.mainMenu = top

        let size = NSSize(width:Home.width,height:Home.height)
        let w = NSWindow(contentRect:NSRect(origin:.zero,size:size),styleMask:[.titled,.closable,.miniaturizable,.fullSizeContentView],backing:.buffered,defer:false)
        window = w
        w.delegate=self
        w.title = "LumaWake"
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isMovableByWindowBackground = true
        w.isReleasedWhenClosed = false
        w.appearance = NSAppearance(named:.darkAqua)
        w.backgroundColor = NSColor(Color.ink)
        w.titlebarSeparatorStyle = .none
        let content = NSHostingView(rootView:Home(s:session).ignoresSafeArea())
        content.sizingOptions = []
        w.contentView = content
        w.setFrame(NSRect(origin:.zero,size:size),display:false)
        w.center()
        session.onChange = { [weak self] in self?.updateStatus() }
        observer = NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didWakeNotification, object:nil,queue:.main) { [weak self] _ in
            MainActor.assumeIsolated { self?.session.tick() }
        }
        show()
    }
    @objc func about() {
        let a = NSAlert()
        a.messageText = "LumaWake"
        a.informativeText = L10n.about.text
        a.addButton(withTitle:L10n.ok.text)
        a.beginSheetModal(for:window)
    }
    @objc func show() {
        NSApp.activate(ignoringOtherApps:true)
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
    }
    @objc func end() { session.stop() }
    @objc func dark() { session.selectDisplay(.dark) }
    func updateStatus() {
        if session.running {
            if statusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
                let menu = NSMenu()
                menu.delegate=self
                item.menu=menu
                statusItem = item
            }
            statusItem?.button?.image = NSImage(systemSymbolName:session.phase == .paused ? "pause.circle":"moon.stars.fill",accessibilityDescription:"LumaWake")
            statusItem?.button?.toolTip = "LumaWake · " + session.status
        } else if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem=nil
        }
    }
    func menuNeedsUpdate(_ menu:NSMenu) {
        menu.removeAllItems()
        menu.addItem(withTitle:session.status+" · "+session.clock,action:nil,keyEquivalent:"")
        menu.addItem(.separator())
        menu.addItem(withTitle:L10n.menuOpen.text,action:#selector(show),keyEquivalent:"").target=self
        if session.phase == .active { menu.addItem(withTitle:L10n.menuSleepDisplay.text,action:#selector(dark),keyEquivalent:"").target=self }
        menu.addItem(withTitle:L10n.stop.text,action:#selector(end),keyEquivalent:"").target=self
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool { show(); return true }
    func windowShouldClose(_ sender:NSWindow) -> Bool { NSApp.terminate(nil); return false }
    func applicationShouldTerminate(_ sender:NSApplication) -> NSApplication.TerminateReply {
        guard session.phase != .idle else { return .terminateNow }
        session.stopForQuit { [weak self] in
            DispatchQueue.main.async {
                if let self=self, self.session.message != nil {
                    self.show()
                    sender.reply(toApplicationShouldTerminate:false)
                } else { sender.reply(toApplicationShouldTerminate:true) }
            }
        }
        return .terminateLater
    }
}
