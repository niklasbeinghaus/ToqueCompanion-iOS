import SwiftUI

struct RobotOfflineView: View {
    let robotName: String
    let connecting: Bool
    let onSettings: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 18) {
                ZStack(alignment: .bottomTrailing) {
                    Circle()
                        .fill(Theme.surface)
                        .frame(width: 132, height: 132)
                        .overlay {
                            Circle().strokeBorder(Theme.track, lineWidth: 1)
                        }
                        .overlay {
                            Image("RobotTab")
                                .renderingMode(.template)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 66, height: 66)
                                .foregroundStyle(Theme.secondary)
                        }
                    Image(systemName: "wifi.slash")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .frame(width: 40, height: 40)
                        .background(Theme.control, in: .circle)
                        .padding(3)
                        .background(Theme.background, in: .circle)
                }
                .accessibilityHidden(true)

                VStack(spacing: 8) {
                    Text(connecting ? LocalizedStringKey("Connecting to robot…") : LocalizedStringKey("Robot unreachable"))
                        .font(.title2.bold())
                        .foregroundStyle(Theme.text)
                        .accessibilityAddTraits(.isHeader)
                    Text(robotName)
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                    Text("Switch on your robot and connect it to your Wi-Fi. Toque will reconnect automatically.")
                        .font(.body)
                        .foregroundStyle(Theme.secondary)
                        .padding(.top, 6)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.center)
            }

            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    ProgressView().tint(Theme.secondary)
                    Text("Automatic reconnection active")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Theme.secondary)
                }
                .accessibilityElement(children: .combine)

                Button {
                    onSettings()
                } label: {
                    Text("Connection settings")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: 400)
        .padding(.top, 56)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity)
    }
}

#if DEBUG
#Preview("Roboter · Offline") {
    TabView {
        Tab("Roboter", image: "RobotTab") {
            NavigationStack {
                ScrollView {
                    RobotOfflineView(robotName: "Monsieur Cuisine Connect", connecting: false, onSettings: {})
                        .padding(.horizontal, 24)
                }
                .background(Theme.background.ignoresSafeArea())
                .navigationTitle("Robot")
                .navigationBarTitleDisplayMode(.inline)
            }
        }
        Tab("Rezepte", systemImage: "book.closed") { Color.clear }
        Tab("Einkaufsliste", systemImage: "cart") { Color.clear }
        Tab("Einstellungen", systemImage: "gearshape") { Color.clear }
    }
    .environment(\.locale, Locale(identifier: "de"))
    .preferredColorScheme(.dark)
    .tint(Theme.accent)
}
#endif
