import SwiftUI
import VaultKit

/// Where the question is written: the model's button, then the field in a
/// capsule of glass, with Send once there is something to ask and Stop
/// while the answer comes. What “@” and “/” propose shows over the field,
/// the models over their button. With no model, a button to connect one is
/// in the field's place.
struct ChatComposer: View {
    @Environment(ChatHost.self) private var host
    @Bindable var chat: ChatSession
    /// What the lists over it can take.
    let room: CGSize
    @State private var field = ChatField.Handle()

    private var picker: MentionPicker { chat.picker }
    private var models: ModelPicker { chat.models }

    var body: some View {
        let height = Self.height
        let isReady = AISettings.shared.isReady
        HStack(alignment: .bottom, spacing: Self.spacing) {
            ModelButton(picker: models, size: height)
            // An answer on its way can still be stopped.
            if isReady || chat.isRunning {
                ChatFieldCapsule(
                    prompt: chat.isEmpty ? String(localized: "Ask anything") : String(localized: "Ask a follow-up"),
                    draft: $chat.draft, handle: field, takesFocus: takesFocus,
                    moved: { caret in
                        models.close()
                        picker.update(chat.draft, caret: caret, among: host.chatNames)
                        chat.shortcuts.update(chat.draft, caret: caret, shown: chat.shown)
                    },
                    pressed: press) {
                    if chat.isRunning {
                        DiscButton(symbol: "stop.fill", help: String(localized: "Stop"), action: chat.stop)
                    } else if chat.draft.hasQuestion && !chat.shortcuts.isShown && isReady {
                        DiscButton(symbol: "arrow.up", help: String(localized: "Send"), action: send)
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                    }
                }
                .animation(Theme.quick, value: chat.draft.hasQuestion)
            } else {
                ConnectButton(picker: models, height: height)
            }
        }
        .overlay(alignment: .top) {
            // From the top of the field up, however tall the list is.
            Color.clear
                .frame(height: 0)
                .overlay(alignment: .bottomLeading) {
                    if models.isShown {
                        ModelList(picker: models, room: room)
                            .fixedSize()
                            .padding(.bottom, 8)
                            .transition(.opacity)
                    } else if picker.isShown {
                        MentionList(picker: picker, pick: pick)
                            .fixedSize()
                            .padding(.leading, height + Self.spacing)
                            .padding(.bottom, 8)
                            .transition(.opacity)
                    } else if chat.shortcuts.isShown {
                        ShortcutList(chat: chat, width: min(ShortcutList.width, room.width - height - Self.spacing), use: use)
                            .fixedSize()
                            .padding(.leading, height + Self.spacing)
                            .padding(.bottom, 8)
                            .transition(.opacity)
                    }
                }
        }
        .animation(Theme.quick, value: models.isShown)
        .animation(Theme.quick, value: picker.isShown)
        .animation(Theme.quick, value: chat.shortcuts.isShown)
        .onChange(of: host.chatMention, initial: true) { _, mention in chat.follow(mention) }
        #if os(macOS)
        .onChange(of: chat.conversation.id) { field.focus() }
        // Their search had the keys.
        .onChange(of: models.isShown) { if !models.isShown { field.focus() } }
        .onChange(of: chat.history.isShown) { if !chat.history.isShown { field.focus() } }
        #else
        .onChange(of: chat.conversation.id) { if takesFocus { field.focus() } }
        // The keyboard leaves its room to the answer, and to the models.
        .onChange(of: chat.isRunning) { if chat.isRunning { field.leave() } }
        .onChange(of: models.isShown) { if models.isShown { field.leave() } }
        #endif
    }

    /// Ready to write as soon as it shows; on iPhone, not over an answer,
    /// which the keyboard would cover.
    private var takesFocus: Bool {
        #if os(macOS)
        true
        #else
        chat.isEmpty && !chat.isRunning
        #endif
    }

    static let spacing: CGFloat = 8
    /// Of one line of text.
    #if os(macOS)
    static let height: CGFloat = 36
    #else
    static let height: CGFloat = 44
    #endif

    private func send() {
        picker.clear()
        chat.shortcuts.clear()
        chat.send(in: host.chatPlace)
    }

    private func use(_ shortcut: ChatShortcut) {
        chat.use(shortcut, about: chat.shortcuts.about, in: host.chatPlace)
    }

    /// Puts the name picked in place of what was typed after “@”.
    private func pick(_ option: MentionPicker.Option) {
        guard let range = picker.range else { return }
        picker.clear()
        field.insert(option.mention, at: range, in: $chat.draft)
    }

    /// A key the field leaves to the chat; false when it is the field's.
    private func press(_ key: ChatField.Key) -> Bool {
        let shortcuts = chat.shortcuts
        switch key {
        case .up, .down:
            if models.isShown {
                models.move(key == .up ? -1 : 1)
            } else if picker.isShown {
                picker.move(key == .up ? -1 : 1)
            } else if shortcuts.isShown {
                shortcuts.move(key == .up ? -1 : 1)
            } else {
                return false
            }
        case .tab:
            if let option = picker.selected {
                pick(option)
            } else if let shortcut = shortcuts.selected {
                use(shortcut)
            } else {
                return false
            }
        case .escape:
            if models.isShown {
                models.close()
            } else if picker.isShown {
                picker.dismiss()
            } else if shortcuts.isShown {
                shortcuts.dismiss()
            } else if shortcuts.isArranging {
                shortcuts.isArranging = false
            } else {
                return false
            }
        case .enter:
            if models.isShown {
                models.pick()
            } else if let option = picker.selected {
                pick(option)
            } else if let shortcut = shortcuts.selected {
                use(shortcut)
            } else if !shortcuts.isShown {
                send()
            }
        }
        return true
    }
}

// MARK: Model

/// A robot in a circle of glass: the models the chat can answer with, on a
/// panel over it.
private struct ModelButton: View {
    let picker: ModelPicker
    let size: CGFloat

    #if os(macOS)
    private static let color = Theme.secondaryText
    #else
    /// As every round button of the iPhone's.
    private static let color = Color.primary
    #endif

    var body: some View {
        let settings = AISettings.shared
        Button(action: picker.toggle) {
            Image("robot")
                .resizable()
                .scaledToFit()
                .frame(width: size * 0.5)
                .foregroundStyle(Self.color)
                .frame(width: size, height: size)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .opacity(settings.sources.isEmpty ? 0.35 : 1)
        .glassEffect(.regular.interactive(!settings.sources.isEmpty), in: .circle)
        .disabled(settings.sources.isEmpty)
        .help(settings.modelTitle.map { String(localized: "Model: \($0)") } ?? String(localized: "Model"))
        .accessibilityLabel(String(localized: "Model"))
        .accessibilityValue(settings.modelTitle ?? "")
    }
}

/// In the field's place and shape while the chat has no model: Settings ›
/// AI, or the models when there are some to pick from.
private struct ConnectButton: View {
    #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    #else
    @Environment(ChatHost.self) private var host
    #endif
    let picker: ModelPicker
    let height: CGFloat

    var body: some View {
        let hasSources = !AISettings.shared.sources.isEmpty
        Button {
            if hasSources {
                picker.toggle()
            } else {
                #if os(macOS)
                SettingsRoute.shared.pane = .ai
                openSettings()
                #else
                host.showsAISettings = true
                #endif
            }
        } label: {
            HStack(spacing: 8) {
                Text(hasSources ? String(localized: "Choose a Model…") : String(localized: "Connect a Model…"))
                    .font(Theme.chat)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.tertiaryText)
            }
            .padding(.leading, 15)
            .padding(.trailing, 14)
            .frame(height: height)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
    }
}

// MARK: Field

/// The field in its capsule of glass, what it asks for while it is empty,
/// and its round button at the end: the same for a question and a shortcut.
struct ChatFieldCapsule<Action: View>: View {
    let prompt: String
    @Binding var draft: ChatDraft
    let handle: ChatField.Handle
    var takesFocus = true
    let moved: (Int?) -> Void
    let pressed: (ChatField.Key) -> Bool
    @ViewBuilder let action: Action

    var body: some View {
        let height = ChatComposer.height
        let shape = RoundedRectangle(cornerRadius: height / 2, style: .continuous)
        let around = (height - DiscButton.size) / 2
        HStack(alignment: .bottom, spacing: 4) {
            ChatField(draft: $draft, inset: (height - ChatField.lineHeight) / 2, handle: handle, takesFocus: takesFocus,
                      moved: moved, pressed: pressed)
                .overlay(alignment: .topLeading) {
                    if draft.isEmpty {
                        Text(prompt)
                            .font(Theme.chat)
                            .foregroundStyle(Theme.tertiaryText)
                            .frame(height: height)
                            .allowsHitTesting(false)
                    }
                }
            action.padding(.bottom, around)
        }
        .padding(.leading, 15)
        .padding(.trailing, around)
        .glassEffect(.regular, in: shape)
        .contentShape(shape)
        .onTapGesture { handle.focus() }
    }
}
