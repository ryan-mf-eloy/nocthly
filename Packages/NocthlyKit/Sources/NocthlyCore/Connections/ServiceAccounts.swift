import Foundation

/// What to call each connection when its service has more than one. With a single account nobody has to be told whose it
/// is, so there is nothing to say.
public struct ServiceAccounts: Hashable, Sendable {
    private struct Account: Hashable, Sendable {
        var service: String
        var label: String
        var account: String?
    }

    /// Only of the services with more than one connection.
    private var shared: [UUID: Account] = [:]

    public init(_ connections: [ConnectionConfig] = [], catalog: [CatalogEntry] = []) {
        var groups: [String: [ConnectionConfig]] = [:]
        for config in connections {
            guard let entry = Self.service(of: config, in: catalog) else { continue }
            groups[entry.id, default: []].append(config)
        }
        for entry in catalog {
            guard let group = groups[entry.id], group.count > 1 else { continue }
            let labels = group.map { Self.label(of: $0, service: entry.name) }
            for (config, label) in zip(group, labels) {
                // Two keys of the same person, for example.
                let isUnique = labels.count { $0 == label } == 1 || label == config.name
                shared[config.id] = Account(service: entry.name, label: isUnique ? label : "\(label) · \(config.name)", account: config.account)
            }
        }
    }

    /// The account, as it is called beside the name of its service. `nil` when the service has only this one.
    public func label(of id: UUID?) -> String? { id.flatMap { shared[$0]?.label } }

    /// The same for a model, which also has to know the address behind a name the person gave.
    public func description(of id: UUID) -> String? {
        guard let found = shared[id] else { return nil }
        guard let account = found.account, !found.label.hasPrefix(account) else { return found.label }
        return "\(found.label) (\(account))"
    }

    /// The name that goes with `label(of:)`: the service's when it has several accounts, else the connection's own.
    public func service(of config: ConnectionConfig) -> String { shared[config.id]?.service ?? config.name }

    /// Both in one line, for where a connection stands alone.
    public func fullName(of config: ConnectionConfig) -> String {
        shared[config.id].map { "\($0.service) · \($0.label)" } ?? config.name
    }

    /// The service a connection is of. One that only borrows the name of a service, at another address, is not of it.
    public static func service(of config: ConnectionConfig, in catalog: [CatalogEntry]) -> CatalogEntry? {
        catalog.first { $0.id == config.catalogID && $0.transport == config.transport }
    }

    /// A name the person gave comes first, then whose it is, then the name it got by itself.
    public static func label(of config: ConnectionConfig, service: String) -> String {
        isAutomatic(config.name, service: service) ? config.account ?? config.name : config.name
    }

    /// `Gmail`, or `Gmail 2` for the second one: nobody chose it.
    public static func isAutomatic(_ name: String, service: String) -> Bool {
        guard name.hasPrefix(service) else { return false }
        let rest = name.dropFirst(service.count)
        return rest.isEmpty || rest.first == " " && rest.dropFirst().allSatisfy(\.isNumber) && rest.count > 1
    }
}
