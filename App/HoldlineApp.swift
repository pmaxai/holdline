import SwiftUI
import HoldlineCore

@main
struct HoldlineApp: App {
    @State var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) var model
    @Environment(\.scenePhase) var scenePhase
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    /// Animation frame of the Battle tab icon while a battle runs elsewhere.
    @State private var battleIconFrame = 0

    /// A battle is being fought while the player looks at another tab.
    private var battleInBackground: Bool {
        model.battle.isFighting && model.tab != .battle
    }

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.tab) {
            BattleView()
                .tabItem {
                    if battleInBackground {
                        Label {
                            Text("Battle")
                        } icon: {
                            BattleTabIcon.image(frame: battleIconFrame)
                        }
                        .accessibilityValue(Text("Battle in progress"))
                    } else {
                        Label("Battle", systemImage: BattleTabIcon.symbol)
                    }
                }
                .tag(AppTab.battle)
            WorkshopView()
                .tabItem { Label("Forge", systemImage: "hammer.fill") }
                .tag(AppTab.workshop)
                .badge(model.tutorial == .openWorkshop ? 1 : 0)
            LabView()
                .tabItem { Label("Arcanum", systemImage: "book.closed.fill") }
                .tag(AppTab.lab)
                .badge(model.tutorial == .openLab ? 1 : 0)
            ArmyView()
                .tabItem { Label("Army", systemImage: "person.3.fill") }
                .tag(AppTab.army)
            StoreView()
                .tabItem { Label("Store", systemImage: "bag.fill") }
                .tag(AppTab.store)
        }
        .tint(Theme.teal)
        .sheet(item: $model.sheet) { sheet in
            switch sheet {
            case .missions: MissionsView()
            case .settings: SettingsView()
            case .welcomeBack(let earnings): WelcomeBackView(earnings: earnings)
            case .starterPack: OfferView(productID: StoreService.starterPackID)
            case .charter: OfferView(productID: StoreService.charterID)
            }
        }
        .fullScreenCover(item: $model.summary) { summary in
            RunSummaryView(summary: summary)
        }
        .overlay { GemConfirmOverlay(inSheet: false) }
        .overlay(alignment: .top) {
            if let toast = model.toast {
                ToastView(toast: toast)
                    .padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .id(toast.id)
            }
        }
        .animation(.spring(duration: 0.35), value: model.toast)
        .task(id: battleInBackground) {
            // Shimmer the Battle tab icon about 12 times a second.
            guard battleInBackground, !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(85))
                battleIconFrame &+= 1
            }
        }
        .task { model.start() }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: model.enterBackground()
            case .active: model.enterForeground()
            default: break
            }
        }
    }
}

struct ToastView: View {
    let toast: Toast

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: toast.systemImage)
                .foregroundStyle(Theme.coins)
            Text(verbatim: toast.text)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.text)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Capsule().fill(Theme.panelRaised))
        .overlay(Capsule().stroke(Theme.stroke))
        .shadow(color: .black.opacity(0.4), radius: 12, y: 6)
        .accessibilityAddTraits(.updatesFrequently)
    }
}
