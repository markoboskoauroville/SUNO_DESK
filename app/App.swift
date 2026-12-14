// Suno Desk (Mac, Swift): Marko's desk for fixing a song's lyrics while it plays and making the new Suno song from it
// (Marko, 14.12.2026: "I have the song down there in the player, I see the waveform ... the text is highlighted as in a
// karaoke player ... then I can edit the text and then I can send it to Suno"). One window: the lyrics in the middle,
// karaoke-style; the player with djay's waveform and sections at the bottom; his Suno at the side; one big button.
// Compiled only by GitHub Actions (public repo SUNO_DESK); the private repo SUNO_DESK_PRIVATE keeps everything.
import AppKit
import SwiftUI

let VERSION = 5
let APP_NAME = "Suno Desk"

// Started from main.swift (the embedded Chromium needs its own start and message loop).
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!

    func applicationDidFinishLaunching(_ n: Notification) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1500, height: 940),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = ""                  // one title only: the name is drawn in the top bar (modules/one-title-only.md)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: 1000, height: 640)
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = SkinStore.shared.skin.windowNSColor
        window.contentView = NSHostingView(rootView: MainView())
        window.delegate = self; window.setFrameAutosaveName("SunoDeskMain"); window.center(); window.makeKeyAndOrderFront(nil)
        buildMenu()
        NSApp.activate(ignoringOtherApps: true)
        enforceOneTitle()
        keys()
        Desk.shared.openStartSong()
        Updater.checkAtStart()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.enforceOneTitle() }
    }

    /// the embedded Chromium closes its browser first, then the window goes
    func windowShouldClose(_ sender: NSWindow) -> Bool { (SunoModel.shared.pane as? CEFPane)?.web.tryClose() ?? true }

    func buildMenu() {
        let menu = NSMenu(); let item = NSMenuItem(); menu.addItem(item)
        let sub = NSMenu()
        sub.addItem(withTitle: "About \(APP_NAME)", action: #selector(about), keyEquivalent: "")
        sub.addItem(withTitle: "Check for Updates…", action: #selector(checkUpdates), keyEquivalent: "")
        sub.addItem(.separator())
        sub.addItem(withTitle: "Quit \(APP_NAME)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.submenu = sub
        let file = NSMenuItem(); menu.addItem(file); let fm = NSMenu(title: "File")
        fm.addItem(withTitle: "Open Song Folder…", action: #selector(openFolder), keyEquivalent: "o")
        fm.addItem(withTitle: "Open Audio File…", action: #selector(openAudio), keyEquivalent: "O")
        fm.addItem(withTitle: "Save Lyrics", action: #selector(save), keyEquivalent: "s")
        fm.addItem(withTitle: "Refresh From Disk", action: #selector(refreshDisk), keyEquivalent: "r")
        fm.addItem(withTitle: "Revert to Suno's Lyrics", action: #selector(revert), keyEquivalent: "")
        fm.addItem(withTitle: "Show Song Folder in Finder", action: #selector(reveal), keyEquivalent: "")
        file.submenu = fm
        let edit = NSMenuItem(); menu.addItem(edit); let em = NSMenu(title: "Edit")
        for (t, s, k) in [("Undo", "undo:", "z"), ("Redo", "redo:", "Z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"),
                          ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] { em.addItem(withTitle: t, action: Selector(s), keyEquivalent: k) }
        edit.submenu = em
        let win = NSMenuItem(); menu.addItem(win); let wm = NSMenu(title: "Window")
        wm.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        wm.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        win.submenu = wm
        NSApp.mainMenu = menu
    }

    @objc func about() { NSApp.orderFrontStandardAboutPanel(nil) }
    @objc func checkUpdates() { Updater.checkAtStart(delay: 0, manual: true) }
    @objc func openFolder() { Desk.shared.chooseFolder() }
    @objc func openAudio() { Desk.shared.chooseAudio() }
    @objc func save() { Desk.shared.saveLyrics() }
    @objc func revert() { Desk.shared.revertLyrics() }
    @objc func refreshDisk() { Desk.shared.refreshAsking() }
    @objc func reveal() { if let f = Desk.shared.folder { NSWorkspace.shared.activateFileViewerSelecting([f]) } }

    /// Space = play / pause, left / right = 5 s, up / down = previous / next line; only when no text field has the focus
    func keys() {
        // ⌘-scroll over the waveform zooms around the mouse; a plain sideways scroll moves a zoomed view
        NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { ev in
            guard let cv = ev.window?.contentView else { return ev }
            let p = CGPoint(x: ev.locationInWindow.x, y: cv.bounds.height - ev.locationInWindow.y)
            let f = WaveGeometry.frame
            guard f.contains(p) else { return ev }
            let d = Desk.shared
            let t = d.viewStart + Double((p.x - f.minX) / max(1, f.width)) * d.visible
            if ev.modifierFlags.contains(.command) {
                let dy = ev.scrollingDeltaY == 0 ? ev.scrollingDeltaX : ev.scrollingDeltaY
                d.zoomBy(pow(1.012, Double(dy) * (ev.hasPreciseScrollingDeltas ? 1 : 8)), around: t); return nil
            }
            if d.zoom > 1.01 && abs(ev.scrollingDeltaX) > abs(ev.scrollingDeltaY) {
                d.viewStart -= Double(ev.scrollingDeltaX) / Double(max(1, f.width)) * d.visible; d.clampView(); return nil
            }
            return ev
        }
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { ev in
            if ev.modifierFlags.contains(.command) { return ev }
            if NSApp.keyWindow?.firstResponder is NSText { return ev }
            let d = Desk.shared
            switch ev.keyCode {
            case 49: d.player.toggle(); return nil
            case 123: d.player.seek(d.player.time - 5); return nil
            case 124: d.player.seek(d.player.time + 5); return nil
            case 126: d.jumpLine(-1); return nil
            case 125: d.jumpLine(1); return nil
            case 34 where !ev.modifierFlags.contains(.option): d.markIn(); return nil      // I: in point at the playhead
            case 31 where !ev.modifierFlags.contains(.option): d.markOut(); return nil     // O: out point
            case 7 where ev.modifierFlags.contains(.option): d.clearRegion(); return nil    // Alt-X: clear in and out
            case 37 where !ev.modifierFlags.contains(.option): d.loop.toggle(); return nil  // L: loop the region
            case 48: d.nextUnsure(); return nil                                             // Tab: the next unsure word
            default: return ev
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ n: Notification) { Desk.shared.saveLyrics(quiet: true) }

    func enforceOneTitle() { window?.titleVisibility = .hidden; if window?.title != "" { window?.title = "" } }
    func windowDidBecomeKey(_ n: Notification) { enforceOneTitle() }
    func windowDidResize(_ n: Notification) { enforceOneTitle() }
    func windowDidEnterFullScreen(_ n: Notification) { enforceOneTitle() }
    func windowDidExitFullScreen(_ n: Notification) { enforceOneTitle() }
}
