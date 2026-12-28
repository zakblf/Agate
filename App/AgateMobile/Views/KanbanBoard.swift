import SwiftUI
import UIKit
import VaultKit

/// A board's columns side by side, in UIKit's own scroll views: one that
/// goes sideways from column to column and stops on a column, and one per
/// column that goes down its cards. UIKit gives each drag to only one of
/// them, by its direction, so the board never moves on a slant, and each
/// follows the finger from the start. A column makes only the cards on
/// screen, as a list does.
struct KanbanBoard: UIViewRepresentable {
    struct Column: Identifiable {
        let id: String
        let header: AnyView
        let items: [BaseItem]
        /// What else the cards are drawn from, such as the fields shown:
        /// the cards are made again only when it or the notes change.
        let look: AnyHashable
        let card: @MainActor (BaseItem) -> AnyView
        /// Takes the ids of notes dropped on the column.
        let drop: @MainActor ([String]) -> Void
    }

    let columns: [Column]
    /// How many columns the screen shows at once, set in Options.
    var perScreen = 1

    func makeUIView(context: Context) -> BoardView { BoardView() }

    func updateUIView(_ view: BoardView, context: Context) {
        view.show(columns, perScreen: perScreen)
    }

    /// The sideways scroll view and its columns.
    final class BoardView: UIView, UIScrollViewDelegate {
        private let scroll = UIScrollView()
        private var columnViews: [String: ColumnView] = [:]
        private var order: [String] = []
        private let spacing: CGFloat = 12
        private var perScreen = 1

        init() {
            super.init(frame: .zero)
            scroll.showsHorizontalScrollIndicator = false
            scroll.showsVerticalScrollIndicator = false
            scroll.alwaysBounceHorizontal = true
            scroll.alwaysBounceVertical = false
            scroll.decelerationRate = .fast
            scroll.contentInsetAdjustmentBehavior = .never
            scroll.delegate = self
            addSubview(scroll)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        func show(_ columns: [Column], perScreen: Int) {
            if perScreen != self.perScreen {
                // Keeps the first column in sight where it was.
                let first = (scroll.contentOffset.x / (columnWidth + spacing)).rounded()
                self.perScreen = perScreen
                setNeedsLayout()
                layoutIfNeeded()
                let farthest = max(0, scroll.contentSize.width - scroll.bounds.width)
                scroll.contentOffset.x = min(farthest, first * (columnWidth + spacing))
            }
            let ids = columns.map(\.id)
            for (id, view) in columnViews where !ids.contains(id) {
                view.removeFromSuperview()
                columnViews[id] = nil
            }
            for column in columns {
                if let view = columnViews[column.id] {
                    view.update(column)
                } else {
                    let view = ColumnView(column)
                    view.board = self
                    columnViews[column.id] = view
                    scroll.addSubview(view)
                }
            }
            if order != ids {
                order = ids
                setNeedsLayout()
            }
        }

        /// The screen's width shared by the columns it shows, the next
        /// column showing at the edge.
        private var columnWidth: CGFloat {
            let count = CGFloat(perScreen)
            let room = bounds.width - Theme.margin * 2 - 36 - (count - 1) * spacing
            return max(perScreen == 1 ? 200 : 110, room / count)
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            scroll.frame = bounds
            let width = columnWidth
            for (index, id) in order.enumerated() {
                columnViews[id]?.frame = CGRect(
                    x: Theme.margin + CGFloat(index) * (width + spacing), y: 0, width: width, height: bounds.height)
            }
            let count = CGFloat(order.count)
            scroll.contentSize = CGSize(
                width: Theme.margin * 2 + count * width + max(0, count - 1) * spacing, height: bounds.height)
        }

        /// The column a drag started on.
        private var startIndex: CGFloat = 0
        /// When a dragged note last turned the board to another column.
        private var lastTurn = Date.distantPast

        /// A note dragged near an edge of the board turns it to the next
        /// column that way, one at a time.
        func dragMoved(to point: CGPoint) {
            guard Date().timeIntervalSince(lastTurn) > 0.7 else { return }
            let edge: CGFloat = 36
            let direction: CGFloat
            if point.x > bounds.width - edge {
                direction = 1
            } else if point.x < edge {
                direction = -1
            } else {
                return
            }
            let step = columnWidth + spacing
            let current = (scroll.contentOffset.x / step).rounded()
            let index = min(max(0, current + direction), CGFloat(max(0, order.count - 1)))
            guard index != current else { return }
            lastTurn = Date()
            let farthest = max(0, scroll.contentSize.width - scroll.bounds.width)
            scroll.setContentOffset(CGPoint(x: min(farthest, index * step), y: 0), animated: true)
        }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            startIndex = (scrollView.contentOffset.x / (columnWidth + spacing)).rounded()
        }

        /// A drag comes to rest on a column, the last one against the right
        /// edge. A small flick, or a fifth of a column, is enough to move
        /// to the next one; never more than one at a time.
        func scrollViewWillEndDragging(
            _ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>
        ) {
            let step = columnWidth + spacing
            let farthest = max(0, scrollView.contentSize.width - scrollView.bounds.width)
            let moved = scrollView.contentOffset.x - startIndex * step
            var index = startIndex
            if velocity.x > 0.1 || (abs(velocity.x) <= 0.1 && moved > step * 0.2) {
                index += 1
            } else if velocity.x < -0.1 || (abs(velocity.x) <= 0.1 && moved < -step * 0.2) {
                index -= 1
            }
            index = min(max(0, index), CGFloat(max(0, order.count - 1)))
            targetContentOffset.pointee.x = min(farthest, index * step)
        }
    }

    /// A column: its header, then its cards in a list of their own. A note
    /// dragged over it lights it in the light accent, as on the Mac, and
    /// moves to it when dropped.
    final class ColumnView: UIView, UICollectionViewDataSource, UIDropInteractionDelegate {
        private let header: UIHostingController<AnyView>
        private let list: UICollectionView
        private var column: Column
        private let headerHeight: CGFloat = 36
        /// The light accent behind the column while a note is over it.
        private let target = UIView()
        weak var board: BoardView?

        init(_ column: Column) {
            self.column = column
            header = UIHostingController(rootView: column.header)
            header.view.backgroundColor = .clear
            header.safeAreaRegions = []
            // One card a line, each as tall as it draws.
            let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(120))
            let group = NSCollectionLayoutGroup.vertical(layoutSize: size, subitems: [NSCollectionLayoutItem(layoutSize: size)])
            let section = NSCollectionLayoutSection(group: group)
            section.interGroupSpacing = 8
            section.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 12, trailing: 0)
            list = UICollectionView(frame: .zero, collectionViewLayout: UICollectionViewCompositionalLayout(section: section))
            super.init(frame: .zero)
            list.backgroundColor = .clear
            list.alwaysBounceVertical = true
            list.alwaysBounceHorizontal = false
            list.showsVerticalScrollIndicator = false
            list.showsHorizontalScrollIndicator = false
            list.contentInsetAdjustmentBehavior = .never
            list.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "card")
            list.dataSource = self
            target.alpha = 0
            target.layer.cornerRadius = Theme.cardRadius
            target.layer.cornerCurve = .continuous
            addSubview(target)
            addSubview(header.view)
            addSubview(list)
            addInteraction(UIDropInteraction(delegate: self))
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        func update(_ column: Column) {
            header.rootView = column.header
            let changed = column.items != self.column.items || column.look != self.column.look
            self.column = column
            if changed { list.reloadData() }
        }

        func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
            column.items.count
        }

        func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "card", for: indexPath)
            let card = column.card(column.items[indexPath.item])
            cell.contentConfiguration = UIHostingConfiguration { card }.margins(.all, 0)
            return cell
        }

        // MARK: Dropping a note

        func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
            session.localDragSession != nil && session.canLoadObjects(ofClass: NSString.self)
        }

        func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnter session: UIDropSession) {
            light(true)
        }

        /// A move, not a copy: no green + under the finger.
        func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession) -> UIDropProposal {
            if let board { board.dragMoved(to: session.location(in: board)) }
            return UIDropProposal(operation: .move)
        }

        func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: UIDropSession) {
            light(false)
        }

        func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: UIDropSession) {
            light(false)
        }

        func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
            light(false)
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            _ = session.loadObjects(ofClass: NSString.self) { [weak self] objects in
                let ids = objects.compactMap { ($0 as? NSString).map(String.init) }
                Task { @MainActor in self?.column.drop(ids) }
            }
        }

        private func light(_ isOn: Bool) {
            target.backgroundColor = UIColor(Theme.accentFill)
            UIView.animate(withDuration: Theme.quickDuration) { self.target.alpha = isOn ? 1 : 0 }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            target.frame = bounds.insetBy(dx: -6, dy: -4)
            header.view.frame = CGRect(x: 0, y: 0, width: bounds.width, height: headerHeight)
            list.frame = CGRect(x: 0, y: headerHeight, width: bounds.width, height: max(0, bounds.height - headerHeight))
        }
    }
}
