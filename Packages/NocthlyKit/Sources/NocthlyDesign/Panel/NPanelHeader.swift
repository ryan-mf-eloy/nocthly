import NocthlyCore
import SwiftUI

/// The first row of a screen, beside the camera housing: where you are at the left, what you can do at the right and
/// nothing in the middle, under the hardware.
public struct NPanelHeader<Leading: View, Trailing: View>: View {
    private let notch: NotchModel
    private let leading: Leading
    private let trailing: Trailing

    public init(
        _ notch: NotchModel, @ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.notch = notch
        self.leading = leading()
        self.trailing = trailing()
    }

    public var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: NTheme.Space.s) { leading }.frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: notch.notchSize.width + NTheme.Space.l, height: 1)
            HStack(spacing: NTheme.Space.s) { trailing }.frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(height: max(notch.notchSize.height, 32))
        .padding(.top, NTheme.Space.xs)
    }
}
