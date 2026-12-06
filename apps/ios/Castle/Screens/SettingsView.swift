import SwiftUI
import CastleKit

/// Appearance, paired receivers, this phone, discovery details, Find video, about. Custom rows on the
/// look's surfaces (tiles in Cinema and Signal, ruled rows in Gallery).
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Appearance.self) private var appearance
    @Environment(\.castleTheme) private var theme
    @State private var forgetting: PairedReceiver?
    @State private var confirmForget = false
    @State private var confirmClearBrowser = false
    @State private var browserCleared = false
    @State private var confirmClearRecents = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CastleMetrics.space7) {
                Text("Settings")
                    .castleDisplay(theme.look == .gallery ? LookMetrics.galleryTitle * 0.75 : LookMetrics.cinemaTitle)
                    .foregroundStyle(theme.text)
                    .accessibilityAddTraits(.isHeader)

                CastleSection(title: String(localized: "Appearance")) {
                    NavigationLink {
                        AppearanceView()
                    } label: {
                        CastleRow(title: appearance.look.displayName,
                                  detail: String(localized: "\(Appearance.familyName(appearance.primaryFamily)) · \(appearance.look.tagline)")) {
                            Circle().fill(theme.primary).frame(width: CastleMetrics.space5, height: CastleMetrics.space5)
                                .accessibilityHidden(true)
                        } trailing: {
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(theme.quiet)
                                .accessibilityHidden(true)
                        }
                    }
                    .buttonStyle(.castleCard)
                    .accessibilityHint(String(localized: "Choose the look and colour"))
                }

                CastleSection(title: String(localized: "Paired TVs"),
                              footer: String(localized: "Forgetting a TV removes its key from this phone and tells the TV, if it's on.")) {
                    if model.paired.isEmpty {
                        CastleRow(title: String(localized: "No paired TVs yet"),
                                  detail: String(localized: "Pairing happens the first time you choose a Castle TV."))
                    } else {
                        ForEach(model.paired) { p in
                            CastleRow(title: p.name,
                                      detail: String(localized: "Paired \(p.pairedAt.formatted(date: .abbreviated, time: .omitted)) · \(p.host)")) {
                                Button("Forget") { forgetting = p; confirmForget = true }
                                    .buttonStyle(.castle(.destructive, size: .small, fullWidth: false))
                            }
                            .contextMenu {
                                Button("Forget", role: .destructive) { forgetting = p; confirmForget = true }
                            }
                        }
                    }
                }

                CastleSection(title: String(localized: "This phone")) {
                    ValueRow(title: String(localized: "Name the TV shows"), value: model.sender.senderName)
                    ValueRow(title: String(localized: "Platform"), value: model.sender.platform == .ipados ? "iPadOS" : "iOS")
                }

                CastleSection(title: String(localized: "Discovery"), footer: discoveryFooter) {
                    ValueRow(title: String(localized: "SSDP multicast"),
                             value: BuildConfig.multicastEnabled ? String(localized: "On") : String(localized: "Off in this build"))
                    ValueRow(title: String(localized: "Google Cast"),
                             value: CastAdapter.isAvailable ? String(localized: "Available") : String(localized: "Unavailable in this build"))
                    ValueRow(title: String(localized: "AirPlay"), value: String(localized: "System picker"))
                }

                linksSection

                CastleSection(title: String(localized: "Find video"),
                              footer: browserCleared
                                ? String(localized: "Cleared. Sites you signed in to in Find video will ask again.")
                                : String(localized: "Find video keeps cookies and sign-ins in Castle's own browser storage, apart from Safari. Clearing signs you out of every site there.")) {
                    Button { confirmClearBrowser = true } label: {
                        CastleRow(title: String(localized: "Clear browser data"), titleColor: theme.errorText)
                    }
                    .buttonStyle(.castleCard)
                    .disabled(browserCleared)
                }

                CastleSection(title: String(localized: "About"),
                              footer: String(localized: "Castle works only on your network. It has no account and sends nothing to any server.")) {
                    ValueRow(title: String(localized: "Version"), value: BuildConfig.version)
                }

                HStack {
                    Spacer()
                    CastleMark(size: CastleMetrics.space8)
                    Spacer()
                }
                .padding(.top, CastleMetrics.space4)
            }
            .padding(.horizontal, LookMetrics.screenPadding)
            .padding(.bottom, CastleMetrics.space9)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .castleScreenBackground()
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .task { await model.reloadPaired() }
        .confirmationDialog(
            String(localized: "Forget \(forgetting?.name ?? "")?"),
            isPresented: $confirmForget,
            titleVisibility: .visible,
            presenting: forgetting
        ) { p in
            Button("Forget", role: .destructive) {
                Task { await model.forget(p) }
                forgetting = nil
            }
        } message: { _ in
            Text("You'll need the PIN or QR code to use it again.")
        }
        .confirmationDialog(String(localized: "Clear Find video's browser data?"), isPresented: $confirmClearBrowser, titleVisibility: .visible) {
            Button("Clear browser data", role: .destructive) {
                Task {
                    await BrowserStorage.clear()
                    browserCleared = true
                }
            }
        } message: {
            Text("Cookies, sign-ins and cached pages from Find video are removed.")
        }
        .confirmationDialog(String(localized: "Clear recent links?"), isPresented: $confirmClearRecents, titleVisibility: .visible) {
            Button(String(localized: "Clear recent links"), role: .destructive) { model.links.clearRecents() }
        } message: {
            Text("Favourites stay. Find video's sign-ins are not affected.")
        }
    }

    /// Settings › Links (ADR 0014): remember recents, clear them, and how many favourites there are.
    private var linksSection: some View {
        @Bindable var links = model.links
        return CastleSection(title: String(localized: "Links"),
                             footer: String(localized: "Recent links and favourites stay on this phone. Clearing browser data doesn't touch them, and they don't touch the browser's cookies.")) {
            Toggle(isOn: $links.remember) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Remember recent links").castleText(.labelLg).foregroundStyle(theme.text)
                    Text("Off: Castle adds nothing new to Recent and keeps what's there.")
                        .castleText(.bodyXs).foregroundStyle(theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(theme.primary)
            .frame(maxWidth: .infinity, minHeight: CastleMetrics.target, alignment: .leading)
            .castleRowSurface()
            Button { confirmClearRecents = true } label: {
                CastleRow(title: String(localized: "Clear recent links"),
                          detail: links.recents.isEmpty ? String(localized: "Nothing to clear") : nil,
                          titleColor: theme.errorText)
            }
            .buttonStyle(.castleCard)
            .disabled(links.recents.isEmpty)
            ValueRow(title: String(localized: "Favourites"), value: links.favorites.count.formatted())
        }
    }

    private var discoveryFooter: String {
        BuildConfig.multicastEnabled
            ? String(localized: "Castle finds TVs with Bonjour, SSDP, a scan of this network, QR codes and addresses.")
            : String(localized: "Castle finds TVs with Bonjour, direct SSDP queries, a scan of this network, QR codes and addresses. Some DLNA TVs only answer SSDP multicast, which needs an Apple entitlement this build doesn't have.")
    }
}

/// Settings › Appearance: the look (three live previews) and the colour (fifteen primaries). Both apply at once.
struct AppearanceView: View {
    @Environment(Appearance.self) private var appearance
    @Environment(\.castleTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var changes = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CastleMetrics.space7) {
                Text("Appearance")
                    .castleDisplay(theme.look == .gallery ? LookMetrics.galleryTitle * 0.75 : LookMetrics.cinemaTitle)
                    .foregroundStyle(theme.text)
                    .accessibilityAddTraits(.isHeader)

                VStack(alignment: .leading, spacing: CastleMetrics.space3) {
                    SectionTitle(String(localized: "Look"))
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(spacing: CastleMetrics.space4))
                        : AnyLayout(HStackLayout(alignment: .top, spacing: CastleMetrics.space3))
                    layout {
                        ForEach(Look.allCases) { look in
                            LookCard(look: look, family: appearance.primaryFamily, systemIsDark: systemIsDark,
                                     isSelected: appearance.look == look) {
                                choose(look)
                            }
                        }
                    }
                    Text(String(localized: "Cinema and Signal are always dark. Gallery follows your iPhone's light or dark setting."))
                        .castleText(.bodyXs)
                        .foregroundStyle(theme.quiet)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: CastleMetrics.space3) {
                    SectionTitle(String(localized: "Colour"))
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: CastleMetrics.space3),
                                             count: typeSize.isAccessibilitySize ? 3 : 5),
                              spacing: CastleMetrics.space4) {
                        ForEach(CastlePrimaryOptions.families, id: \.self) { family in
                            Swatch(family: family, isSelected: appearance.primaryFamily == family) {
                                withAnimation(.castle(reduceMotion)) { appearance.setPrimary(family) }
                                changes += 1
                            }
                        }
                    }
                    Text(String(localized: "Buttons, the glow and the mark follow your colour. The App Store icon stays pink."))
                        .castleText(.bodyXs)
                        .foregroundStyle(theme.quiet)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, LookMetrics.screenPadding)
            .padding(.bottom, CastleMetrics.space9)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .castleScreenBackground()
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .sensoryFeedback(.selection, trigger: changes)
    }

    /// The system's own appearance (the window may be forced dark by the current look).
    private var systemIsDark: Bool {
        if theme.look == .gallery { return colorScheme == .dark }
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        return scene?.traitCollection.userInterfaceStyle == .dark
    }

    private func choose(_ look: Look) {
        guard look != appearance.look else { return }
        withAnimation(reduceMotion ? .easeInOut(duration: CastleMetrics.durationFast) : .easeInOut(duration: CastleMetrics.durationSlow)) {
            appearance.setLook(look)
        }
        changes += 1
    }
}

/// One look: a live miniature of its Home, built from the real look view with sample screens.
private struct LookCard: View {
    let look: Look
    let family: String
    let systemIsDark: Bool
    let isSelected: Bool
    let action: @MainActor () -> Void
    @Environment(\.castleTheme) private var theme

    var body: some View {
        let previewTheme = CastleTheme.resolve(look: look, family: family, systemIsDark: systemIsDark,
                                               increasedContrast: theme.increasedContrast, reduceTransparency: theme.reduceTransparency)
        Button { action() } label: {
            VStack(alignment: .leading, spacing: CastleMetrics.space3) {
                LookPreview(look: look, theme: previewTheme)
                    .overlay(alignment: .topTrailing) {
                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(theme.onPrimary)
                                .frame(width: CastleMetrics.space6, height: CastleMetrics.space6)
                                .background(theme.primary, in: Circle())
                                .padding(CastleMetrics.space2)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: CastleMetrics.radiusMd + 2, style: .continuous)
                            .strokeBorder(isSelected ? theme.primary : theme.hairline,
                                          lineWidth: isSelected ? CastleMetrics.focusRing + 0.5 : CastleMetrics.hairline)
                            .padding(-4)
                    }
                    .padding(4)
                VStack(alignment: .leading, spacing: 2) {
                    Text(look.displayName).castleText(.labelLg).foregroundStyle(theme.text)
                    Text(look.tagline).castleText(.bodyXs).foregroundStyle(theme.quiet)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.castleCard)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "\(look.displayName) look"))
        .accessibilityValue(look.tagline)
        .accessibilityAddTraits(isSelected ? AccessibilityTraits([.isButton, .isSelected]) : AccessibilityTraits.isButton)
    }
}

/// The real look Home at reference size (390 × 844), scaled to the card's width.
private struct LookPreview: View {
    let look: Look
    let theme: CastleTheme

    var body: some View {
        let size = CGSize(width: LookMetrics.referenceWidth, height: LookMetrics.referenceHeight)
        GeometryReader { geo in
            let scale = geo.size.width / size.width
            LookHome(look: look, content: .sample, actions: .preview)
                .frame(width: size.width, height: size.height)
                .environment(\.castleTheme, theme)
                .environment(\.colorScheme, theme.isDark ? .dark : .light)
                .environment(\.dynamicTypeSize, .large)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
        .aspectRatio(size.width / size.height, contentMode: .fit)
        .background(theme.background)
        .clipShape(RoundedRectangle(cornerRadius: CastleMetrics.radiusMd, style: .continuous))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// One primary family: a filled circle, ringed when chosen.
private struct Swatch: View {
    let family: String
    let isSelected: Bool
    let action: @MainActor () -> Void
    @Environment(\.castleTheme) private var theme
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = CastleMetrics.target

    var body: some View {
        Button { action() } label: {
            VStack(spacing: CastleMetrics.space1 + 2) {
                Circle()
                    .fill(theme.swatch(family))
                    .frame(width: side, height: side)
                    .padding(5)
                    .overlay(Circle().strokeBorder(isSelected ? theme.text : Color.clear, lineWidth: CastleMetrics.focusRing))
                    .overlay {
                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.system(size: side * 0.36, weight: .bold))
                                .foregroundStyle(Color(theme.isDark ? (CastlePrimaryOptions.dark[family]?.onPrimary ?? theme.scheme.onPrimary)
                                                                    : (CastlePrimaryOptions.light[family]?.onPrimary ?? theme.scheme.onPrimary)))
                        }
                    }
                Text(Appearance.familyName(family))
                    .castleText(.labelSm)
                    .foregroundStyle(isSelected ? theme.text : theme.quiet)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: CastleMetrics.target)
            .contentShape(Rectangle())
        }
        .buttonStyle(.castleCard)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Appearance.familyName(family))
        .accessibilityAddTraits(isSelected ? AccessibilityTraits([.isButton, .isSelected]) : AccessibilityTraits.isButton)
    }
}
