import NocthlyDesign
import SwiftUI

/// Reading from the disk takes a moment nobody sees. The spinner is only for when it takes longer.
struct LateSpinner: View {
    @State private var isShown = false

    var body: some View {
        ZStack { if isShown { NSpinner(size: 16, color: NTheme.textSecondary).transition(.opacity) } }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .nAnimation(.control, value: isShown)
            .task {
                try? await Task.sleep(for: .milliseconds(300))
                isShown = !Task.isCancelled
            }
    }
}
