import Foundation

public protocol DefaultProvider {
    associatedtype Value: Codable, Hashable, Sendable
    static var defaultValue: Value { get }
}

/// Codable property that falls back to its default when the key is missing or no longer decodes.
@propertyWrapper
public struct Defaulted<Provider: DefaultProvider>: Codable, Hashable, Sendable {
    public var wrappedValue: Provider.Value

    public init() { wrappedValue = Provider.defaultValue }
    public init(wrappedValue: Provider.Value) { self.wrappedValue = wrappedValue }

    public init(from decoder: any Decoder) throws {
        wrappedValue = (try? decoder.singleValueContainer().decode(Provider.Value.self)) ?? Provider.defaultValue
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(wrappedValue)
    }
}

extension KeyedDecodingContainer {
    public func decode<P>(_ type: Defaulted<P>.Type, forKey key: Key) throws -> Defaulted<P> {
        try decodeIfPresent(type, forKey: key) ?? Defaulted()
    }
}

public enum TrueDefault: DefaultProvider { public static var defaultValue: Bool { true } }
public enum FalseDefault: DefaultProvider { public static var defaultValue: Bool { false } }
public enum HalfDefault: DefaultProvider { public static var defaultValue: Double { 0.5 } }
public enum FifteenDefault: DefaultProvider { public static var defaultValue: Double { 15 } }
public enum ZeroDefault: DefaultProvider { public static var defaultValue: Int { 0 } }
public enum ThirtyDefault: DefaultProvider { public static var defaultValue: Int { 30 } }
public enum SixtyDefault: DefaultProvider { public static var defaultValue: Int { 60 } }
public enum TenMinutesDefault: DefaultProvider { public static var defaultValue: [Int] { [10] } }

public enum NilDefault<Wrapped: Codable & Hashable & Sendable>: DefaultProvider {
    public static var defaultValue: Wrapped? { nil }
}

public enum EmptyDefault<Value: RangeReplaceableCollection & Codable & Hashable & Sendable>: DefaultProvider {
    public static var defaultValue: Value { Value() }
}

public enum EmptyDictionaryDefault<Key: Codable & Hashable & Sendable, Element: Codable & Hashable & Sendable>: DefaultProvider {
    public static var defaultValue: [Key: Element] { [:] }
}

public enum FirstCaseDefault<Value: CaseIterable & Codable & Hashable & Sendable>: DefaultProvider {
    public static var defaultValue: Value { Value.allCases.first! }
}

public protocol DefaultInitializable { init() }

public enum InitDefault<Value: DefaultInitializable & Codable & Hashable & Sendable>: DefaultProvider {
    public static var defaultValue: Value { Value() }
}

extension AppSettings.General: DefaultInitializable {}
extension AppSettings.Appearance: DefaultInitializable {}
extension AppSettings.Privacy: DefaultInitializable {}
extension AppSettings.AI: DefaultInitializable {}
extension AppSettings.Assistant: DefaultInitializable {}
extension AppSettings.Calendars: DefaultInitializable {}
extension AppSettings.Meetings: DefaultInitializable {}
extension AppSettings.Notes: DefaultInitializable {}
extension AppSettings.Storage: DefaultInitializable {}
extension AppSettings.Capture: DefaultInitializable {}
extension AppSettings.Clipboard: DefaultInitializable {}
extension AppSettings.Player: DefaultInitializable {}
extension AppSettings.Projects: DefaultInitializable {}
