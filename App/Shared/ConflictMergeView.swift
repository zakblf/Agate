import SwiftUI
import VaultKit

/// Two versions of a note one under the other, as a code editor shows a
/// merge conflict: the lines both share in gray, folded when long, and at
/// each difference this version's lines over the other's, with a choice of
/// which to keep: this one, the other, or both. Without `choices` it only
/// shows the differences, as a past version against the note.
struct ConflictMergeView: View {
    let conflict: NoteConflict
    /// What this version and the other are called above their lines.
    let mineTitle: String
    let theirsTitle: String
    var choices: Binding<[Int: NoteConflict.Choice]>?

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 8) {
            if conflict.changeIDs.isEmpty {
                Text("The two versions are the same.")
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.vertical, 8)
            }
            ForEach(conflict.blocks) { block in
                switch block {
                case .same(_, let lines):
                    SameLines(lines: lines)
                case .change(let id, let mine, let theirs):
                    change(id: id, mine: mine, theirs: theirs)
                }
            }
        }
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func change(id: Int, mine: [String], theirs: [String]) -> some View {
        let choice = choices?.wrappedValue[id] ?? .mine
        VStack(alignment: .leading, spacing: 0) {
            DiffLines(
                title: mineTitle, lines: mine, tint: BaseColor.blue.color,
                isKept: choices == nil || choice != .theirs)
            DiffLines(
                title: theirsTitle, lines: theirs, tint: BaseColor.green.color,
                isKept: choices == nil || choice != .mine)
            if let choices {
                CapsulePicker(NoteConflict.Choice.allCases, selection: Binding(
                    get: { choices.wrappedValue[id] ?? .mine },
                    set: { choices.wrappedValue[id] = $0 }
                )) { choice in
                    switch choice {
                    case .mine: String(localized: "This Version")
                    case .theirs: String(localized: "The Other")
                    case .both: String(localized: "Both")
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(8)
            }
        }
        .background(Theme.fill, in: .rect(cornerRadius: Theme.cardRadius, style: .continuous))
        .clipShape(.rect(cornerRadius: Theme.cardRadius, style: .continuous))
    }
}

/// Lines both versions share: in gray, the middle folded past six.
private struct SameLines: View {
    let lines: [String]
    @State private var isOpen = false

    var body: some View {
        let folds = lines.count > 6 && !isOpen
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array((folds ? Array(lines.prefix(2)) : lines).enumerated()), id: \.offset) { _, line in
                LineText(line: line)
            }
            if folds {
                Button {
                    isOpen = true
                } label: {
                    Text(Self.unchanged(lines.count - 4))
                        .font(Theme.small)
                        .foregroundStyle(Theme.tertiaryText)
                        .padding(.vertical, 2)
                }
                .buttonStyle(.plain)
                ForEach(Array(lines.suffix(2).enumerated()), id: \.offset) { _, line in
                    LineText(line: line)
                }
            }
        }
        .foregroundStyle(Theme.secondaryText)
        .padding(.horizontal, 8)
    }

    static func unchanged(_ count: Int) -> String {
        count == 1 ? String(localized: "1 unchanged line") : String(localized: "\(count) unchanged lines")
    }
}

/// One side of a difference: its name, then its lines on its color,
/// struck through when they are not kept.
private struct DiffLines: View {
    let title: String
    let lines: [String]
    let tint: Color
    let isKept: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(Theme.sectionTitle)
                .foregroundStyle(tint)
                .padding(.bottom, 2)
            if lines.isEmpty {
                Text("Nothing here")
                    .font(Theme.small.italic())
                    .foregroundStyle(Theme.tertiaryText)
            }
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                LineText(line: line)
                    .strikethrough(!isKept)
                    .opacity(isKept ? 1 : 0.45)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(tint.opacity(isKept ? 0.12 : 0.04))
        .accessibilityElement(children: .combine)
        .accessibilityValue(isKept ? String(localized: "Kept") : String(localized: "Left out"))
    }
}

private struct LineText: View {
    let line: String

    var body: some View {
        // An empty line keeps its height.
        Text(line.isEmpty ? " " : line)
            .font(.system(.body, design: .monospaced))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
