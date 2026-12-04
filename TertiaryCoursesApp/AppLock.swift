import SwiftUI
import LocalAuthentication

/// How long a sign-in lasts on this device before it must be confirmed again,
/// with Face ID (when turned on) or a fresh email-code / password sign-in.
/// The server session itself lasts 60 days from the last use; these are shorter.
enum SessionLength: String, CaseIterable, Identifiable {
    case oneDay = "1d", threeDays = "3d", sevenDays = "7d", thirtyDays = "30d", always = "always"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .oneDay: "1 day"
        case .threeDays: "3 days"
        case .sevenDays: "7 days"
        case .thirtyDays: "30 days"
        case .always: "Ask every time"
        }
    }

    /// nil: ask every time the app is opened.
    var interval: TimeInterval? {
        switch self {
        case .oneDay: 86_400
        case .threeDays: 3 * 86_400
        case .sevenDays: 7 * 86_400
        case .thirtyDays: 30 * 86_400
        case .always: nil
        }
    }
}

/// The device's sign-in settings (kept on this device, not on the account) and Face ID.
enum AppLock {
    static let lengthKey = "security.sessionLength"
    static let biometricsKey = "security.biometricUnlock"
    static let lastAuthKey = "security.lastAuth"
    static let offeredKey = "security.biometricOffered"

    static var length: SessionLength {
        SessionLength(rawValue: UserDefaults.standard.string(forKey: lengthKey) ?? "") ?? .thirtyDays
    }

    static var biometricsEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: biometricsKey) }
        set { UserDefaults.standard.set(newValue, forKey: biometricsKey) }
    }

    /// When this person last signed in or unlocked the app.
    static var lastAuth: Date? {
        get { UserDefaults.standard.object(forKey: lastAuthKey) as? Date }
        set { UserDefaults.standard.set(newValue, forKey: lastAuthKey) }
    }

    static func markAuthenticated() { lastAuth = Date() }

    /// True when the chosen period has passed since the last sign-in or unlock.
    /// A session from before this setting existed starts its period now.
    static func periodExpired(now: Date = Date()) -> Bool {
        guard let interval = length.interval else { return true }
        guard let last = lastAuth else { markAuthenticated(); return false }
        return now.timeIntervalSince(last) >= interval
    }

    // MARK: Face ID

    enum Biometry { case faceID, touchID, opticID, none }

    /// The biometrics this device has set up (none when not enrolled).
    static var biometry: Biometry {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return .none }
        switch context.biometryType {
        case .faceID: return .faceID
        case .touchID: return .touchID
        case .opticID: return .opticID
        default: return .none
        }
    }

    /// The device's biometric hardware, enrolled or not (for labels).
    static var biometryHardware: Biometry {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType {
        case .faceID: return .faceID
        case .touchID: return .touchID
        case .opticID: return .opticID
        default: return .none
        }
    }

    static var biometryName: String {
        switch biometryHardware {
        case .touchID: "Touch ID"
        case .opticID: "Optic ID"
        default: "Face ID"
        }
    }

    static var biometryIcon: String {
        switch biometryHardware {
        case .touchID: "touchid"
        case .opticID: "opticid"
        default: "faceid"
        }
    }

    /// Unlocking is possible: Face ID / Touch ID, or the device passcode behind it.
    static var canUnlock: Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    }

    /// Face ID (or Touch ID), falling back to the device passcode.
    /// `biometricsOnly` is used when turning the setting on, to prove Face ID works.
    static func authenticate(reason: String, biometricsOnly: Bool = false) async -> Result<Void, AuthFailure> {
        let context = LAContext()
        context.localizedFallbackTitle = biometricsOnly ? "" : nil
        let policy: LAPolicy = biometricsOnly ? .deviceOwnerAuthenticationWithBiometrics : .deviceOwnerAuthentication
        var error: NSError?
        guard context.canEvaluatePolicy(policy, error: &error) else {
            return .failure(.unavailable("\(biometryName) is not set up on this iPhone. Turn it on in Settings > \(biometryName) & Passcode."))
        }
        do {
            try await context.evaluatePolicy(policy, localizedReason: reason)
            return .success(())
        } catch let e as LAError where [.userCancel, .systemCancel, .appCancel, .userFallback].contains(e.code) {
            return .failure(.cancelled)
        } catch {
            return .failure(.unavailable("\(biometryName) did not recognise you. Try again, or sign in another way."))
        }
    }

    enum AuthFailure: Error {
        case cancelled
        case unavailable(String)
        var message: String? {
            if case .unavailable(let m) = self { return m }
            return nil
        }
    }
}

/// Shown over the app when the sign-in period has passed and Face ID is turned on.
struct LockView: View {
    @EnvironmentObject private var store: LearnerStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var busy = false
    @State private var error: String?
    @State private var tried = false

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                AcademyBrandHeader(appName: Site.appName)
                    .padding(.top, 40)

                VStack(spacing: 16) {
                    AvatarView(image: store.avatar, name: store.learner?.fullName ?? "", size: 72)
                    VStack(spacing: 4) {
                        Text(store.learner.map { "Welcome back, \($0.firstName)" } ?? "Welcome back")
                            .font(.title3.bold())
                            .multilineTextAlignment(.center)
                        Text("Unlock to continue.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    Button { Task { await unlock() } } label: {
                        HStack(spacing: 8) {
                            if busy { ProgressView().tint(.white) } else { Image(systemName: AppLock.biometryIcon) }
                            Text("Unlock with \(AppLock.biometryName)")
                        }
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .foregroundStyle(.white)
                        .background(Theme.brand, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(busy)
                    .accessibilityIdentifier("unlock")

                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }

                    Button("Sign in another way") { Task { await store.signOut() } }
                        .font(.subheadline.weight(.medium))
                        .disabled(busy)
                        .accessibilityIdentifier("signInAnotherWay")
                }
                .padding(20)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.cardBorder))
            }
            .padding(20)
        }
        .background(
            LinearGradient(colors: [Theme.page, Theme.accentSoft], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
        )
        // Ask for Face ID straight away, once per lock, when the app is in front.
        .task { if scenePhase == .active { await autoUnlock() } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await autoUnlock() } }
            if phase == .background { tried = false }
        }
    }

    private func autoUnlock() async {
        guard !tried, !busy else { return }
        tried = true
        await unlock()
    }

    private func unlock() async {
        busy = true
        error = nil
        defer { busy = false }
        error = await store.unlock()
    }
}

/// Account > Sign-in: Face ID and how long to stay signed in.
struct SignInSettingsSection: View {
    @AppStorage(AppLock.lengthKey) private var length = SessionLength.thirtyDays.rawValue
    @AppStorage(AppLock.biometricsKey) private var biometrics = false
    @State private var message: String?

    private var choice: SessionLength { SessionLength(rawValue: length) ?? .thirtyDays }

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { biometrics }, set: { on in Task { await setBiometrics(on) } })) {
                Label("Unlock with \(AppLock.biometryName)", systemImage: AppLock.biometryIcon)
            }
            .tint(Theme.brand)
            .accessibilityIdentifier("biometricToggle")

            Picker(selection: Binding(get: { length }, set: { new in
                length = new
                // A new choice starts counting from now.
                AppLock.markAuthenticated()
            })) {
                ForEach(SessionLength.allCases) { Text($0.label).tag($0.rawValue) }
            } label: {
                Label("Keep me signed in", systemImage: "clock.arrow.circlepath")
            }
            .accessibilityIdentifier("sessionLength")

            if let message {
                Text(message).font(.footnote).foregroundStyle(.red)
            }
        } header: {
            Text("Sign-in")
        } footer: {
            Text(footer)
        }
    }

    private var footer: String {
        let name = AppLock.biometryName
        switch (choice.interval == nil, biometrics) {
        case (true, true):
            return "\(name) is asked every time you open the app. You can always sign in with your email code or password instead."
        case (true, false):
            return "You sign in with your email code or password every time you open the app. Turn on \(name) to unlock it with a glance."
        case (false, true):
            return "After \(choice.label) the app asks for \(name) (or your iPhone passcode). You can always sign in with your email code or password instead."
        case (false, false):
            return "After \(choice.label) you sign in again with your email code or password. Turn on \(name) to unlock it with a glance instead."
        }
    }

    private func setBiometrics(_ on: Bool) async {
        message = nil
        guard on else { biometrics = false; return }
        switch await AppLock.authenticate(reason: "Turn on \(AppLock.biometryName) for \(Site.appName).", biometricsOnly: true) {
        case .success:
            biometrics = true
            AppLock.markAuthenticated()
        case .failure(let f):
            biometrics = false
            message = f.message
        }
    }
}
