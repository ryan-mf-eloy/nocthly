import AppKit
import Foundation

/// Opens the app again once this copy is gone. macOS gives some permissions only to a copy that starts after them.
public enum AppRelauncher {
    /// Call it right before quitting. A small shell waits for this process to end, for as long as saving may take, and
    /// gives up when the person decides to stay.
    public static func schedule() {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        // The path is an argument and never part of the script, so nothing in it can run.
        let script = """
        i=0; while /bin/kill -0 "$1" 2>/dev/null; do i=$((i+1)); [ $i -gt 150 ] && exit 1; /bin/sleep 0.1; done
        exec /usr/bin/open "$2"
        """
        process.arguments = [
            "-c", script, "nocthly", String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundleURL.path,
        ]
        try? process.run()
    }
}
