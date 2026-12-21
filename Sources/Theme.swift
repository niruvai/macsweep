import SwiftUI
import AppKit

// MARK: - Module colours and text

extension Pane {
    var colors: [Color] {
        switch self {
        case .smart: return [Color(red: 0.13, green: 0.83, blue: 0.75), Color(red: 0.16, green: 0.45, blue: 0.98)]
        case .lens: return [Color(red: 0.62, green: 0.36, blue: 0.98), Color(red: 0.95, green: 0.33, blue: 0.70)]
        case .large: return [Color(red: 1.00, green: 0.66, blue: 0.20), Color(red: 0.97, green: 0.36, blue: 0.24)]
        case .duplicates: return [Color(red: 0.35, green: 0.47, blue: 1.00), Color(red: 0.55, green: 0.30, blue: 0.95)]
        case .uninstaller: return [Color(red: 1.00, green: 0.38, blue: 0.45), Color(red: 0.86, green: 0.18, blue: 0.42)]
        case .leftovers: return [Color(red: 0.98, green: 0.78, blue: 0.25), Color(red: 0.94, green: 0.50, blue: 0.16)]
        case .optimize: return [Color(red: 0.30, green: 0.85, blue: 0.45), Color(red: 0.10, green: 0.65, blue: 0.62)]
        }
    }

    var gradient: LinearGradient {
        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    var subtitle: String {
        switch self {
        case .smart: return "Find and remove junk in one go"
        case .lens: return "See what's taking up your disk"
        case .large: return "Big files you may have forgotten"
        case .duplicates: return "Identical copies of the same file"
        case .uninstaller: return "Remove apps completely"
        case .leftovers: return "Files left by apps you deleted"
        case .optimize: return "Keep your Mac fast and tidy"
        }
    }
}

// MARK: - Building blocks

struct IconTile: View {
    let systemImage: String
    let gradient: LinearGradient
    var size: CGFloat = 28

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(gradient)
                .shadow(color: .black.opacity(0.12), radius: size * 0.08, y: size * 0.04)
            Image(systemName: systemImage)
                .font(.system(size: size * 0.48, weight: .semibold))
                .foregroundStyle(Color.white)
        }
        .frame(width: size, height: size)
    }
}

struct PageHeader: View {
    let pane: Pane

    var body: some View {
        HStack(spacing: 14) {
            IconTile(systemImage: pane.icon, gradient: pane.gradient, size: 46)
            VStack(alignment: .leading, spacing: 3) {
                Text(pane.rawValue).font(.system(size: 24, weight: .bold, design: .rounded))
                Text(pane.subtitle).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 24)
        .padding(.top, 18)
        .padding(.bottom, 6)
    }
}

struct Card<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.primary.opacity(0.07))
            )
            .shadow(color: .black.opacity(0.04), radius: 8, y: 3)
    }
}

struct RingGauge: View {
    let fraction: Double
    let colors: [Color]
    var lineWidth: CGFloat = 9

    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.08), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: CGFloat(min(max(fraction, 0.001), 1)))
                .stroke(AngularGradient(colors: colors + [colors.first ?? .blue], center: .center),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeInOut(duration: 0.6), value: fraction)
        }
    }
}

/// A compact stat with a ring, used at the top of Smart Scan.
struct RingStat: View {
    let title: String
    let icon: String
    let fraction: Double
    let colors: [Color]
    let main: String
    let detail: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        Card {
            HStack(spacing: 14) {
                ZStack {
                    RingGauge(fraction: fraction, colors: colors, lineWidth: 7)
                    Image(systemName: icon).font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom))
                }
                .frame(width: 54, height: 54)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .textCase(.uppercase)
                    Text(main).font(.system(size: 18, weight: .bold, design: .rounded)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    if let actionTitle, let action {
                        Button(actionTitle, action: action)
                            .buttonStyle(.link)
                            .font(.caption.weight(.semibold))
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

/// Big round button used for the main action of a page.
struct GlowButton: View {
    let title: String
    let colors: [Color]
    var busy: Bool = false
    var size: CGFloat = 150
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .shadow(color: (colors.last ?? .blue).opacity(0.45), radius: 22, y: 8)
                Circle().stroke(Color.white.opacity(0.35), lineWidth: 2).padding(6)
                if busy {
                    TimelineView(.animation) { ctx in
                        let angle = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.2) / 1.2 * 360
                        Circle()
                            .trim(from: 0, to: 0.28)
                            .stroke(Color.white, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                            .rotationEffect(.degrees(angle))
                            .padding(14)
                    }
                }
                Text(title)
                    .font(.system(size: size * 0.15, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.white)
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(busy)
    }
}

/// Wide gradient button for secondary page actions.
struct GradientButtonStyle: ButtonStyle {
    let colors: [Color]

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .background(
                Capsule().fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
            )
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

struct EmptyState: View {
    let pane: Pane
    let text: String

    var body: some View {
        VStack(spacing: 14) {
            IconTile(systemImage: pane.icon, gradient: pane.gradient, size: 72)
                .opacity(0.9)
            Text(text).font(.title3.weight(.medium)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension View {
    /// Rounded, outlined look for lists inside a page.
    func cardList() -> some View {
        self
            .listStyle(.inset)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.primary.opacity(0.07)))
    }

    /// Standard spacing for a page under its header.
    func pagePadding() -> some View {
        self.padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 20)
    }
}
