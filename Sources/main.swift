import AppKit

// Touched first so the launch metric measures real startup work.
_ = AppDelegate.launchTime

let application = NSApplication.shared
let appDelegate = AppDelegate()
application.delegate = appDelegate
application.setActivationPolicy(.regular)
application.run()
