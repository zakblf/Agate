import SwiftUI

/// Settings › Appearance: one line for each setting, its symbol, its name
/// and what it is now on the right, as on every page of Settings. Each is
/// picked in a menu over its line, but for the app's icon, which has a
/// sheet of its own.
struct AppearanceSections: View {
    @Environment(MobileModel.self) private var model
    @AppStorage(DockItem.foldedKey) private var foldedItem = DockItem.home
    @State private var picksIcon = false

    var body: some View {
        @Bindable var model = model
        Section {
            Picker(selection: $model.appearance) {
                ForEach(AppAppearance.allCases) { Label($0.title, systemImage: $0.symbol) }
            } label: {
                Label("Theme", systemImage: "circle.lefthalf.filled")
            } currentValueLabel: {
                Text(model.appearance.title)
            }
            Picker(selection: $model.accent) {
                ForEach(AccentChoice.allCases) { accent in
                    Label {
                        Text(accent.title)
                    } icon: {
                        Image(uiImage: Self.dot(accent))
                    }
                }
            } label: {
                Label("Accent Color", systemImage: "paintpalette")
            } currentValueLabel: {
                Text("\(Image(uiImage: Self.dot(model.accent, size: 14)))  \(model.accent.title)")
            }
            Toggle(isOn: $model.isBoring) {
                Label("Boring Mode", systemImage: "moon.zzz")
            }
        }
        .settingsMenus()
        Section {
            Button { picksIcon = true } label: {
                LabeledContent {
                    Image(model.appIcon.icon(for: model.accent).pebbleImageName)
                        .resizable()
                        .aspectRatio(1, contentMode: .fit)
                        .frame(width: 28)
                        .clipShape(.rect(cornerRadius: 7, style: .continuous))
                } label: {
                    Label("App Icon", systemImage: "app")
                }
                .contentShape(.rect)
            }
            .foregroundStyle(Color.primary)
            .accessibilityValue(model.appIcon.icon(for: model.accent).title)
            .sheet(isPresented: $picksIcon) { AppIconSheet() }
            Picker(selection: Binding(get: { foldedItem.orHome }, set: { foldedItem = $0 })) {
                ForEach(DockItem.shown, id: \.self) { Label($0.title, systemImage: $0.symbol) }
            } label: {
                Label("Bar Button", systemImage: "dock.rectangle")
            } currentValueLabel: {
                Text(foldedItem.orHome.title)
            }
        } footer: {
            Text("Scrolling down folds the bar to this button and +.")
        }
        .settingsMenus()
    }

    /// The color as a picture: a menu keeps no color of ours but a
    /// picture's.
    private static func dot(_ accent: AccentChoice, size: CGFloat = 20) -> UIImage {
        let size = CGSize(width: size, height: size)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIColor(accent.tint).setFill()
            UIBezierPath(ovalIn: CGRect(origin: .zero, size: size)).fill()
        }
        .withRenderingMode(.alwaysOriginal)
    }
}

extension View {
    /// The rows of Settings whose values are picked in a menu: in gray, as
    /// every value, rather than in the accent.
    fileprivate func settingsMenus() -> some View {
        pickerStyle(.menu)
            .tint(Theme.secondaryText)
            .listRowBackground(Theme.card)
    }
}

/// The app's icons in a sheet over Settings, large and side by side, each
/// with its reflection: the one on the Home Screen is outlined, a tap puts
/// another there at once.
private struct AppIconSheet: View {
    @Environment(MobileModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    private static let side: CGFloat = 88
    private static let corner: CGFloat = 20

    var body: some View {
        let shown = model.appIcon.icon(for: model.accent).galleryTile(dark: colorScheme == .dark)
        NavigationStack {
            VStack(spacing: 20) {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 18) {
                            ForEach(AppIconOption.galleryCases) { option in
                                icon(option, isShown: option == shown)
                                    .id(option)
                            }
                        }
                        .scrollTargetLayout()
                        .padding(.vertical, 6)
                    }
                    .contentMargins(.horizontal, 24, for: .scrollContent)
                    .scrollTargetBehavior(.viewAligned)
                    .onAppear { proxy.scrollTo(shown, anchor: .center) }
                }
                Toggle("Match Accent Color", isOn: Binding(
                    get: { model.appIcon == .matchingAccent },
                    set: { model.appIcon = $0 ? .matchingAccent : .pebble(shown) }))
                    .padding(.horizontal, 24)
                Spacer(minLength: 0)
            }
            .padding(.top, 12)
            .navigationTitle("App Icon")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    CloseButton { dismiss() }
                }
            }
        }
        // A sheet does not get the app's toggle style.
        .toggleStyle(.accentSwitch)
        .presentationDetents([.height(330)])
    }

    private func icon(_ option: AppIconOption, isShown: Bool) -> some View {
        Button {
            model.appIcon = .pebble(option)
        } label: {
            VStack(spacing: 0) {
                picture(option)
                    .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
                    .padding(4)
                    .choiceOutline(isShown, cornerRadius: Self.corner + 4)
                // On a polished shelf.
                picture(option)
                    .scaleEffect(y: -1)
                    .frame(height: 30, alignment: .top)
                    .clipped()
                    .mask { LinearGradient(colors: [.black.opacity(0.28), .clear], startPoint: .top, endPoint: .bottom) }
                    .accessibilityHidden(true)
                Text(option.title)
                    .font(Theme.small)
                    .foregroundStyle(isShown ? Color.primary : Theme.secondaryText)
            }
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("\(option.title) icon")
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }

    private func picture(_ option: AppIconOption) -> some View {
        Image(option.pebbleImageName)
            .resizable()
            .aspectRatio(1, contentMode: .fit)
            .frame(width: Self.side)
            .clipShape(.rect(cornerRadius: Self.corner, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Self.corner, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            }
    }
}
