import Foundation
import NocthlyCore

/// What a command does, for someone who never opens a terminal.
nonisolated enum CommandWords {
    static func explain(_ transport: ConnectionTransport) -> String {
        guard case .stdio(let command, let arguments, _) = transport else { return "" }
        let program = command.split(separator: "/").last.map(String.init) ?? command
        let verbs: Set<String> = ["run", "exec", "dlx", "tool", "x", "install"]
        let plain = arguments.filter { !$0.hasPrefix("-") && !verbs.contains($0) }
        let what = revealed(plain.first ?? program)
        let end = L("com o mesmo acesso que você, sempre que abre.", "with the access you have, every time it opens.")
        return switch program.lowercased() {
        case "npx", "bunx", "npm", "pnpm", "yarn":
            L("O Nocthly baixa \(what) do npm e o roda \(end)", "Nocthly downloads \(what) from npm and runs it \(end)")
        case "uvx", "uv", "pipx":
            L("O Nocthly baixa \(what) do PyPI e o roda \(end)", "Nocthly downloads \(what) from PyPI and runs it \(end)")
        case "docker", "podman":
            L("O Nocthly roda um contêiner do Docker sempre que abre.", "Nocthly runs a Docker container every time it opens.")
        case "sh", "bash", "zsh":
            L("O Nocthly roda este script \(end)", "Nocthly runs this script \(end)")
        case "node", "bun", "deno", "python", "python3":
            L("O Nocthly roda o arquivo \(what) \(end)", "Nocthly runs the file \(what) \(end)")
        default:
            L("O Nocthly roda o programa \(revealed(program)) \(end)", "Nocthly runs the program \(revealed(program)) \(end)")
        }
    }
}
