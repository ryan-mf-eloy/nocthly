import AppKit
import NocthlyAudio

// A second copy of the app that only asks macOS about the sound of other apps, or looks whether it is allowed.
if CommandLine.arguments.contains(SystemAudioPermission.argument) { SystemAudioPermission.answerAndExit() }

let delegate = AppDelegate()
let application = NSApplication.shared
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
