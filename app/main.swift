// main.swift: the start. The embedded Chromium (CEF, cef/ in the private repo) starts first on its own profile
// (~/Library/Application Support/Suno Groq Desk/CEF, his Suno sign-in stays there), then its message loop runs the app.
// If Chromium cannot start (another copy open on the same profile), the app runs on WebKit and says so.
import AppKit

let app = CEFApplication.shared
let cefProfile = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("Suno Groq Desk/CEF").path
Engine.chromium = UserDefaults.standard.string(forKey: "engine") != "webkit" && CEFRuntime.start(withCachePath: cefProfile, userAgent: nil)
let appDelegate = AppDelegate()
app.delegate = appDelegate
app.setActivationPolicy(.regular)
if Engine.chromium {
    CEFRuntime.runMessageLoop()
    CEFRuntime.shutdown()
} else {
    app.run()
}
exit(0)
