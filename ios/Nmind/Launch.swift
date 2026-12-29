import SwiftUI
import UIKit

// What the App Store asks of a 1.0 that the rest of the app doesn't need to know about: the build
// kind, the privacy and support links, and the consent before the camera reads a face.

enum Build {
    /// Run in Xcode builds Debug: the readouts, Developer mode and the version label stay on for
    /// testing. An App Store build is Release and leaves them out.
    static let debug: Bool = {
        #if DEBUG
        return true
        #else
        return false
        #endif
    }()
}

/// The two web pages the app links to. Fill them in here, in one place, once they exist. Until
/// then the links stay hidden, so a reviewer never finds one that goes nowhere.
enum AppLinks {
    static let privacyPolicy = ""
    static let support = ""

    static var privacyURL: URL? { url(privacyPolicy) }
    static var supportURL: URL? { url(support) }
    private static func url(_ s: String) -> URL? {
        guard s.hasPrefix("https://") else { return nil }
        return URL(string: s)
    }
}

/// Consent before any face data is used (Apple's developer agreement, 3.3.3(K)). Asked before the
/// camera starts for the first time; "Not now" leaves the start screen as it is and asks again next
/// time you play.
final class Consent: ObservableObject {
    static let shared = Consent()
    private static let key = "nmind.consent.v1"

    @Published private(set) var agreed: Bool
    @Published var asking = false
    private var pending: (() -> Void)?

    private init() { agreed = UserDefaults.standard.bool(forKey: Consent.key) }

    /// Runs `action` now if consent is given, or asks first and runs it on Agree.
    func whenAgreed(_ action: @escaping () -> Void) {
        if agreed { action(); return }
        pending = action
        asking = true
    }

    func agree() {
        agreed = true
        UserDefaults.standard.set(true, forKey: Consent.key)
        asking = false
        let a = pending
        pending = nil
        // let the sheet close before the camera prompt opens
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { a?() }
    }

    func notNow() {
        pending = nil
        asking = false
    }
}

/// The consent screen: what the camera is used for, what stays on the phone, and the notice about
/// moving patterns. Wording from the privacy policy.
struct ConsentView: View {
    @ObservedObject var consent = Consent.shared

    var body: some View {
        ZStack {
            Palette.bg.opacity(0.94).ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    Image(systemName: "eye")
                        .font(.title2).foregroundStyle(Palette.teal)
                    Text("Your eyes are the controls")
                        .font(.system(size: 26, weight: .medium)).foregroundStyle(Palette.foam)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Nmind follows your eyes and face with the front camera while you play. It also reads small color changes in your skin to animate the visuals.")
                        .font(.subheadline).foregroundStyle(Palette.mist)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Camera images are never saved or sent. Your eye calibration stays on this iPhone.")
                        .font(.subheadline).foregroundStyle(Palette.mist)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.subheadline).foregroundStyle(Palette.amber)
                            .padding(.top, 1)
                        Text("Moving patterns ahead: if you have photosensitive epilepsy or have ever had a seizure, ask a doctor before you play.")
                            .font(.subheadline).foregroundStyle(Palette.foam)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Palette.current.opacity(0.45)))

                    Button(action: { consent.agree() }) {
                        Text("Agree and continue")
                            .font(.headline).foregroundStyle(Palette.bg)
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(RoundedRectangle(cornerRadius: 14).fill(Palette.teal))
                    }
                    Button(action: { consent.notNow() }) {
                        Text("Not now")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.foam)
                            .frame(maxWidth: .infinity).padding(.vertical, 11)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Palette.teal, lineWidth: 1))
                    }
                    if let u = AppLinks.privacyURL {
                        Link("Privacy policy", destination: u)
                            .font(.footnote).foregroundStyle(Palette.teal)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(22)
                .background(RoundedRectangle(cornerRadius: 22).fill(Palette.glass))
                .overlay(RoundedRectangle(cornerRadius: 22).stroke(Palette.current, lineWidth: 1))
                .padding(.horizontal, 18)
                .padding(.vertical, 40)
            }
        }
    }
}

/// The privacy policy and support links, under the privacy line on the start screen. Hidden until
/// their addresses are filled in.
struct AppLinksRow: View {
    var body: some View {
        if AppLinks.privacyURL != nil || AppLinks.supportURL != nil {
            HStack(spacing: 18) {
                if let u = AppLinks.privacyURL { Link("Privacy policy", destination: u) }
                if let u = AppLinks.supportURL { Link("Support", destination: u) }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Palette.teal)
        }
    }
}

/// Opens Nmind's page in Settings, where camera access is turned back on.
func openAppSettings() {
    if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
}
