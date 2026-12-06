import SwiftUI

@main
struct TruthScanApp: App {
    @AppStorage("truthscan.hasAcceptedDisclaimer") private var hasAcceptedDisclaimer = false
    @State private var showDisclaimerModal = false

    var body: some Scene {
        WindowGroup {
            HomeView()
                .task {
                    await PurchaseManager.shared.start()
                }
                .onAppear {
                    if !hasAcceptedDisclaimer {
                        showDisclaimerModal = true
                    } else {
                        AdManager.shared.configureAndStartIfNeeded()
                    }
                }
                .sheet(isPresented: $showDisclaimerModal) {
                    DisclaimerModalView {
                        hasAcceptedDisclaimer = true
                        showDisclaimerModal = false
                        AdManager.shared.configureAndStartIfNeeded()
                    }
                }
        }
    }
}
