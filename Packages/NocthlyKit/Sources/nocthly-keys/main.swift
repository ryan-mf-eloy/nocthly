import Foundation
import NocthlyCore
import NocthlySystem

// Two copies of this program with different signatures are, for the Mac, two versions of the app.
// usage: nocthly-keys <service> old|set|get|drop
let arguments = CommandLine.arguments
guard arguments.count == 3 else { exit(2) }
let drawer = KeychainDrawer(service: arguments[1]), vault = SecretVault(drawer)

func say(_ text: String) { print(text) }

do {
    switch arguments[2] {
    // An item as the app wrote them before there was a vault.
    case "old": try drawer.write("old", to: "first")
    case "set": try vault.setSecret("value", for: "second")
    case "get":
        do {
            say("first=\(try vault.secret(for: "first") ?? "-") second=\(try vault.secret(for: "second") ?? "-")")
        } catch is SecretsClosed {
            say("closed")
        }
    case "drop": for name in try drawer.names() { try drawer.remove(name) }
    default: exit(2)
    }
    say("items=\(try drawer.names().sorted().joined(separator: ","))")
} catch {
    say("error: \(error)")
    exit(1)
}
