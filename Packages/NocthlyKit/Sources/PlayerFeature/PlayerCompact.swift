import NocthlyCore
import NocthlyDesign
import SwiftUI

/// At the left of the closed notch: the cover.
public struct PlayerCompactLeading: View {
    private let services: AppServices

    public init(services: AppServices) { self.services = services }

    public var body: some View { Image(systemName: "music.note") }
}

/// At the right of the closed notch: that it is playing.
public struct PlayerCompactTrailing: View {
    private let services: AppServices

    public init(services: AppServices) { self.services = services }

    public var body: some View { Image(systemName: "waveform") }
}
