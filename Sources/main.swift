import AppKit

signal(SIGPIPE, SIG_IGN)
let application = NSApplication.shared
let delegate = DeskDelegate()
application.setActivationPolicy(.regular)
application.delegate = delegate
application.run()
