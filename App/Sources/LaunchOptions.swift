import Foundation

/// Flags for development and CI. None of them is needed to use the app.
struct LaunchOptions {
    /// Sample data in memory. Reads and changes nothing on this Mac.
    var isDemo = false
    /// Steps through the screens on `SIGUSR1`. Demo only.
    var hasTour = false
    /// Lets screen captures show the app, to test it and to record it. Demo only.
    var isVisibleToCapture = false
    /// Draws a camera housing on a screen without one.
    var simulatesNotch = false
    /// Measures the app, prints the result and quits.
    var measures = false
    /// Measures only the closed notch, for the cost of what is on in the settings.
    var measuresOnlyRest = false

    init(arguments: [String] = CommandLine.arguments, environment: [String: String] = ProcessInfo.processInfo.environment) {
        hasTour = arguments.contains("--tour")
        isDemo = hasTour || arguments.contains("--demo")
        isVisibleToCapture = arguments.contains("--visible-to-capture")
        simulatesNotch = arguments.contains("--fake-notch")
        measuresOnlyRest = environment["NOCTHLY_PERF"] == "rest"
        measures = measuresOnlyRest || environment["NOCTHLY_PERF"] == "1"
    }
}
