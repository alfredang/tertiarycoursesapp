import SwiftUI
import UserNotifications

@main
struct TertiaryCoursesApp: App {
    @StateObject private var store = LearnerStore()
    @StateObject private var catalog = CatalogStore()
    @StateObject private var favourites = FavouritesStore()

    init() {
        // Selected segment in segmented pickers: brand blue, semibold — more visible than the default.
        UISegmentedControl.appearance().setTitleTextAttributes(
            [.foregroundColor: Theme.accentUI, .font: UIFont.systemFont(ofSize: 14, weight: .semibold)],
            for: .selected
        )
        UNUserNotificationCenter.current().delegate = ReminderDelegate.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(catalog)
                .environmentObject(favourites)
        }
    }
}

/// Tertiary Courses palette: white + deep blue in light, and a dark counterpart.
/// Every colour adapts, so screens only ever use these and the semantic styles.
enum Theme {
    private static func dynamic(light: UIColor, dark: UIColor) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? dark : light }
    }
    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> UIColor {
        UIColor(red: r / 255, green: g / 255, blue: b / 255, alpha: 1)
    }

    /// Brand blue for text, icons and tinted controls: deep blue #0B3D8E on light,
    /// a lighter tint on dark so it stays readable.
    static let accentUI = dynamic(light: rgb(11, 61, 142), dark: rgb(92, 153, 250))
    static let accent = Color(uiColor: accentUI)
    static let accentSoft = Color(uiColor: dynamic(light: rgb(11, 61, 142).withAlphaComponent(0.10),
                                                   dark: rgb(92, 153, 250).withAlphaComponent(0.18)))
    /// Solid brand fills that carry white text (badge, selected day, primary buttons).
    static let brand = Color(uiColor: dynamic(light: rgb(11, 61, 142), dark: rgb(31, 94, 199)))
    static let accentDark = Color(red: 10 / 255, green: 45 / 255, blue: 111 / 255)  // gradient bottom #0A2D6F
    static let brandTop = Color(red: 11 / 255, green: 61 / 255, blue: 142 / 255)    // #0B3D8E, both themes
    static let success = Color(uiColor: dynamic(light: UIColor(red: 0.11, green: 0.55, blue: 0.29, alpha: 1),
                                                dark: UIColor(red: 0.30, green: 0.80, blue: 0.47, alpha: 1)))
    static let warning = Color(uiColor: dynamic(light: UIColor(red: 0.80, green: 0.45, blue: 0.0, alpha: 1),
                                                dark: UIColor(red: 1.0, green: 0.70, blue: 0.25, alpha: 1)))
    static let page = Color(uiColor: dynamic(light: UIColor(red: 0.97, green: 0.97, blue: 0.98, alpha: 1),
                                             dark: .systemGroupedBackground))
    static let card = Color(uiColor: dynamic(light: .white, dark: .secondarySystemGroupedBackground))
    static let cardBorder = Color(uiColor: dynamic(light: UIColor(red: 0.88, green: 0.88, blue: 0.90, alpha: 1),
                                                   dark: UIColor(white: 1, alpha: 0.14)))
}

/// The appearance the app is showing. Signed in, it follows the account's saved
/// theme; signed out, the device setting. The last value is cached so launch
/// does not flash.
enum Appearance {
    private static let key = "appearance.theme"

    static var cached: ThemeChoice {
        ThemeChoice(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .light
    }

    static func apply(_ choice: ThemeChoice, remember: Bool = true) {
        if remember { UserDefaults.standard.set(choice.rawValue, forKey: key) }
        let style: UIUserInterfaceStyle = switch choice {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
        for scene in UIApplication.shared.connectedScenes {
            for window in (scene as? UIWindowScene)?.windows ?? [] {
                window.overrideUserInterfaceStyle = style
            }
        }
    }

    static func reset() {
        UserDefaults.standard.removeObject(forKey: key)
        apply(.light, remember: false)   // the sign-in page is always light
    }
}

/// Brand mark at the top of every tab: the TC LMS badge + the site name.
struct BrandHeader: View {
    var body: some View {
        HStack(spacing: 8) {
            VStack(spacing: -2) {
                Text("TC")
                    .font(.system(size: 11, weight: .heavy))
                Text(Site.code)
                    .font(.system(size: 7, weight: .bold))
            }
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(
                LinearGradient(colors: [Theme.brandTop, Theme.accentDark], startPoint: .top, endPoint: .bottom),
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            Text(Site.siteName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Site.siteName)
    }
}

extension View {
    /// Places the brand mark in the top navigation bar. Apply inside each tab's NavigationStack.
    func brandToolbar() -> some View {
        toolbar { ToolbarItem(placement: .principal) { BrandHeader() } }
    }
}

/// Signed out: browse courses + sign in. Signed in: the learner's LMS.
struct RootView: View {
    @EnvironmentObject private var store: LearnerStore
    @EnvironmentObject private var catalog: CatalogStore
    @EnvironmentObject private var favourites: FavouritesStore
    @Environment(\.scenePhase) private var scenePhase

    /// The sign-in pages (Sign In, Admin sign-in) are always light, whatever the device
    /// setting. Signed in (or restoring a session), the account's saved appearance.
    private func applyAppearance() {
        Appearance.apply(store.restoring || store.isSignedIn ? Appearance.cached : .light, remember: false)
    }

    var body: some View {
        Group {
            if store.restoring {
                ProgressView()
                    .controlSize(.large)
                    .tint(Theme.accent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.page)
            } else if store.isSignedIn && store.locked {
                // Replaces the tabs (and closes any open page) until Face ID unlocks.
                LockView()
            } else if store.isSignedIn {
                LearnerTabs()
            } else {
                GuestTabs()
            }
        }
        .tint(Theme.accent)
        .onAppear { applyAppearance() }
        .onChange(of: store.isSignedIn) { _, signedIn in
            applyAppearance()
            if !signedIn { favourites.clear() }
        }
        .alert("Favourites", isPresented: Binding(get: { favourites.toggleError != nil },
                                                  set: { if !$0 { favourites.toggleError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(favourites.toggleError ?? "") }
        .onChange(of: store.restoring) { _, _ in applyAppearance() }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: Task { await store.didBecomeActive() }
            case .background: store.didEnterBackground()
            default: break
            }
        }
        .task {
            async let r: Void = store.restore()
            async let c: Void = catalog.refresh()
            _ = await (r, c)
        }
    }
}

/// `START_TAB` selects the first tab (used by screenshot automation).
private let startTab = ProcessInfo.processInfo.environment["START_TAB"].flatMap(Int.init) ?? 0

struct GuestTabs: View {
    @State private var selection = startTab

    var body: some View {
        TabView(selection: $selection) {
            SignInView()
                .tabItem { Label("Sign In", systemImage: "person.crop.circle") }
                .tag(0)
            CatalogView()
                .tabItem { Label("Courses", systemImage: "books.vertical.fill") }
                .tag(1)
            AboutView()
                .tabItem { Label("About", systemImage: "info.circle.fill") }
                .tag(2)
        }
    }
}

struct LearnerTabs: View {
    @EnvironmentObject private var store: LearnerStore

    // The tabs follow the role being viewed, as in the TIA TMS app:
    //   Learner:   My Classes, Calendar, Certificates, Browse, Support (Account opens from My Profile)
    //   Trainer:   My Classes, Calendar, Payout, Hours, Account
    //   Admin:     Home, Calendar, Courses, Account
    //   Developer, Marketing, Franchise Admin: Home, Courses, Account
    var body: some View {
        TabView(selection: $store.tab) {
            if let role = store.staffRole {
                staffHome(role)
                    .tabItem { Label("Home", systemImage: "house.fill") }
                    .tag(LearnerStore.dashboardTab)
                if role == "admin" {
                    AdminCalendarView()
                        .tabItem { Label("Calendar", systemImage: "calendar") }
                        .tag(1)
                }
                CatalogView()
                    .tabItem { Label("Courses", systemImage: "books.vertical.fill") }
                    .tag(2)
            } else {
                ClassesView()
                    .tabItem { Label("My Classes", systemImage: "graduationcap.fill") }
                    .tag(0)
                CalendarView()
                    .tabItem { Label("Calendar", systemImage: "calendar") }
                    .tag(1)
                if store.isTrainer {
                    PayoutView()
                        .tabItem { Label("Payout", systemImage: "banknote.fill") }
                        .tag(2)
                    TrainingHoursView()
                        .tabItem { Label("Hours", systemImage: "clock.fill") }
                        .tag(3)
                } else {
                    CertificatesView()
                        .tabItem { Label("Certificates", systemImage: "rosette") }
                        .tag(2)
                    CatalogView()
                        .tabItem { Label("Browse", systemImage: "books.vertical.fill") }
                        .tag(LearnerStore.browseTab)
                    SupportView()
                        .tabItem { Label("Support", systemImage: "lifepreserver") }
                        .tag(3)
                }
            }
            if store.hasAccountTab {
                AccountView()
                    .tabItem { Label("Account", systemImage: "person.crop.circle.fill") }
                    .tag(LearnerStore.accountTab)
            }
        }
        .sheet(isPresented: $store.showProfile) { AccountView(asSheet: true) }
        // A staff view opens on its dashboard.
        .onAppear {
            if store.staffRole != nil, store.tab == 0 { store.tab = LearnerStore.dashboardTab }
            #if DEBUG
            // Screenshot automation: OPEN_PROFILE=1 opens My Profile (the Account page).
            if ProcessInfo.processInfo.environment["OPEN_PROFILE"] == "1" {
                if store.hasAccountTab { store.tab = LearnerStore.accountTab } else { store.showProfile = true }
            }
            #endif
        }
        .alert("Signed in", isPresented: Binding(get: { store.roleNotice != nil }, set: { if !$0 { store.roleNotice = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(store.roleNotice ?? "") }
        // Offered once after sign-in, after any role notice.
        .background {
            Color.clear.alert("Use \(AppLock.biometryName)?", isPresented: Binding(
                get: { store.offerBiometrics && store.roleNotice == nil },
                set: { if !$0 && store.offerBiometrics { Task { await store.answerBiometricOffer(false) } } }
            )) {
                Button("Use \(AppLock.biometryName)") { Task { await store.answerBiometricOffer(true) } }
                Button("Not Now", role: .cancel) { Task { await store.answerBiometricOffer(false) } }
            } message: {
                Text("Unlock \(Site.appName) with \(AppLock.biometryName) instead of signing in again. You can change this and how long you stay signed in under My Profile > Sign-in.")
            }
        }
    }

    @ViewBuilder private func staffHome(_ role: String) -> some View {
        switch role {
        case "admin": AdminHomeView()
        case "developer": DeveloperHomeView()
        default: StaffDashboardView(role: role)
        }
    }
}
