// Ported from the iOS app's DashboardView (reconbot/blinkengraphs-ios): the Verdict, Connection
// and Public Address sections and the card chrome (docs/adr/0012).
import AppKit
import BlinkengraphsCore
import SwiftUI

extension NetworkWindow {
    // MARK: - Verdict

    struct VerdictBanner: View {
        let findings: [Finding]
        /// Diagnostics is off, so there is no Verdict (spec rules/probe-group.md, "Off").
        let off: Bool
        /// The Link the Verdict speaks for: the default route.
        let link: String?
        /// Opened by Sign in, shown with a Captive Portal Finding (spec rules/verdict.md).
        let signIn: URL?
        @Environment(\.palette) private var palette
        @Environment(\.colorScheme) private var scheme

        var body: some View {
            let lead = findings.min { $0.severity < $1.severity }
            let rest = findings.filter { $0 != lead }
            let tint = off ? palette.textWeak : palette.severity(lead?.severity ?? .ok)
            let radius = palette.cardRadius + 2
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: off ? "pause.circle" : icon(lead?.severity ?? .ok))
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(tint)
                            .symbolEffect(.pulse, isActive: lead?.severity == .crit)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(
                                [link, lead.map { $0.domain == .clear ? "Verdict" : domainName($0.domain) } ?? "Verdict"]
                                    .compactMap { $0 }.joined(separator: " · ")
                            )
                            .font(.caption.weight(.semibold)).textCase(.uppercase).tracking(0.8)
                            .foregroundStyle(tint)
                            Text(off ? "Diagnostics off" : lead?.headline ?? "Measuring…")
                                .font(.system(.title3, design: palette.design, weight: .semibold))
                                .foregroundStyle(palette.text)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    ForEach(Array(rest.enumerated()), id: \.offset) { _, f in
                        Label(f.headline, systemImage: icon(f.severity))
                            .font(.subheadline)
                            .foregroundStyle(palette.severity(f.severity))
                    }
                }
                .accessibilityElement(children: .combine)
                if !off { SignInButton(findings: findings, url: signIn, tint: tint) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [tint.opacity(0.22), tint.opacity(0.06)],
                            startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                    .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(palette.card))
            }
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(tint.opacity(0.55), lineWidth: max(1, palette.borderWidth))
            )
            .shadow(color: tint.opacity(scheme == .dark ? 0.35 : 0.15), radius: 18, y: 4)
            .animation(.smooth, value: lead)
        }

        private func domainName(_ d: FaultDomain) -> String {
            switch d {
            case .localLoad: "This device"
            case .lan: "Local network"
            case .isp: "ISP"
            case .dns: "DNS"
            case .remote: "Remote"
            case .icmpFiltering: "ICMP filtered"
            case .selfSaturation: "Upload saturated"
            case .offline: "Offline"
            case .vpn: "VPN"
            case .captivePortal: "Captive portal"
            case .clear: "All clear"
            case .paused: "Paused"
            }
        }
    }

    static func icon(_ s: Severity) -> String {
        switch s {
        case .crit: "xmark.octagon.fill"
        case .warn: "exclamationmark.triangle.fill"
        case .ok: "checkmark.seal.fill"
        }
    }

    // MARK: - Connection

    struct ConnectionChips: View {
        let path: PathState
        @Environment(\.palette) private var palette

        var body: some View {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if !path.satisfied {
                        chip("No network path", "wifi.slash", tint: palette.severity(.crit))
                    } else {
                        ForEach(path.shownInterfaces, id: \.self) { chip($0, symbol($0)) }
                        if path.ipv4 { chip("IPv4", "4.circle") }
                        if path.ipv6 { chip("IPv6", "6.circle") }
                        if let gw = path.gateway { chip(gw, "point.3.connected.trianglepath.dotted") }
                        if let q = path.linkQuality { chip(q, "waveform.path.ecg") }
                        if path.expensive { chip("Metered", "dollarsign.circle") }
                        if path.constrained { chip("Low Data", "tortoise") }
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollClipDisabled()
        }

        /// One chip per kind. iOS lists every interface it could use, several cellular ones among them,
        /// and a VPN app's tunnel even when it carries nothing; VPN shows only when traffic goes through it.
        private func symbol(_ interface: String) -> String {
            switch interface {
            case "Wi-Fi": "wifi"
            case let s where s.hasPrefix("Cellular"): "antenna.radiowaves.left.and.right"
            case "Ethernet": "cable.connector"
            case "VPN": "lock.shield"
            default: "network"
            }
        }

        private func chip(_ text: String, _ symbol: String, tint: Color? = nil) -> some View {
            Label(text, systemImage: symbol)
                .font(.footnote.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(tint ?? palette.text)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Capsule().fill(palette.card))
                .overlay(Capsule().strokeBorder(tint?.opacity(0.6) ?? palette.cardEdge, lineWidth: 1))
        }
    }

    // MARK: - Public Address

    /// spec rules/public-address.md, "Reading the answers".
    struct PublicAddressCard: View {
        let readings: [IPFamily: PublicAddressReading]
        /// The Public Address members that are on.
        let families: [IPFamily]
        /// Why a lookup can't finish now, shown instead of "Looking up…" that would never end.
        var blocked: String?
        @Environment(\.palette) private var palette

        var body: some View {
            Card(title: "Public Address", accent: palette.color("color.section.upload")) {
                VStack(alignment: .leading, spacing: 10) {
                    if families.contains(.ipv4) { row("IPv4", readings[.ipv4], family: "IPv4") }
                    if families.contains(.ipv6) { row("IPv6", readings[.ipv6], family: "IPv6") }
                }
            }
        }

        private func row(_ label: String, _ r: PublicAddressReading?, family: String) -> some View {
            HStack(alignment: .firstTextBaseline) {
                Text(label).font(.caption.weight(.semibold)).foregroundStyle(palette.textWeak)
                    .frame(width: 36, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    switch r?.state {
                    case nil:
                        Text(blocked ?? "Looking up…").foregroundStyle(palette.textWeak)
                    case .none?:
                        Text("No \(family) internet").foregroundStyle(palette.textWeak)
                    case .nat64?:
                        Text("IPv6-only network with NAT64").foregroundStyle(palette.text)
                        if let a = r?.address {
                            CopyableAddress(address: a, prefix: "shared IPv4 ", font: .caption, color: palette.textWeak)
                        }
                    case .agree?:
                        address(r?.address, asn: r?.asn)
                    case .single?:
                        address(r?.address, asn: r?.asn)
                        Text("one source: \(r?.source == .dns ? "DNS" : "HTTPS") only")
                            .font(.caption).foregroundStyle(palette.textWeak)
                    case .differ?:
                        if let a = r?.dns { CopyableAddress(address: a, prefix: "DNS ", color: palette.text) }
                        if let a = r?.https { CopyableAddress(address: a, prefix: "HTTPS ", color: palette.text) }
                        Label("DNS and HTTPS leave by different paths", systemImage: "arrow.triangle.branch")
                            .font(.caption).foregroundStyle(palette.severity(.warn))
                    }
                }
                .font(.callout)
                Spacer(minLength: 0)
            }
        }

        @ViewBuilder private func address(_ a: String?, asn: String?) -> some View {
            if let a { CopyableAddress(address: a, color: palette.text) }
            if let asn { Text("AS\(asn)").font(.caption).foregroundStyle(palette.textWeak) }
        }
    }

    // MARK: - Shared card chrome

    /// A card with the Windows panel's accent tick beside its title.
    struct Card<Trailing: View, Content: View>: View {
        let title: String
        var accent: Color
        @ViewBuilder var trailing: Trailing
        @ViewBuilder var content: Content
        @Environment(\.palette) private var palette

        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Capsule().fill(accent).frame(width: 3, height: 14)
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 8)
                    trailing
                }
                content
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: palette.cardRadius, style: .continuous).fill(palette.card))
            .overlay {
                // The Theme's corner radius and border; a width of 0 draws none (spec tokens/README.md, "Style").
                if palette.borderWidth > 0 {
                    RoundedRectangle(cornerRadius: palette.cardRadius, style: .continuous)
                        .strokeBorder(palette.cardEdge, lineWidth: palette.borderWidth)
                }
            }
        }
    }

    struct Footer: View {
        @Environment(\.palette) private var palette

        var body: some View {
            let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
            Text("app \(version) · spec \(SpecResources.specVersion)")
                .font(.caption2).monospacedDigit()
                .foregroundStyle(palette.textWeak)
                .frame(maxWidth: .infinity)
                .padding(.top, 6)
        }
    }

    /// spec rules/probe-stats.md: displays show whole milliseconds.
    static func ms(_ v: Double?) -> String { v.map(RTT.display) ?? "—" }

    static func percent(_ loss: Double) -> String { "\(Int((loss * 100).rounded()))%" }

    /// An address a click copies, confirmed in place for a moment.
    private struct CopyableAddress: View {
        let address: String
        var prefix = ""
        var font: Font = .callout
        let color: Color
        @State private var copied = false

        var body: some View {
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(address, forType: .string)
                copied = true
                Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    copied = false
                }
            } label: {
                Text(copied ? "Copied" : prefix + address)
                    .font(font).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
                    .contentTransition(.opacity)
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.success, trigger: copied) { _, now in now }
            .accessibilityLabel(prefix + address)
            .accessibilityHint("Copies the address")
        }
    }
}

extension NetworkWindow.Card where Trailing == EmptyView {
    init(title: String, accent: Color, @ViewBuilder content: () -> Content) {
        self.init(title: title, accent: accent, trailing: { EmptyView() }, content: content)
    }
}
