import AppKit

/// The page of the panel with the names they taught her: write one in, press one to take it off.
@MainActor final class NamesPage: Flipped, NSTextFieldDelegate {
    /// What is on it changed, or they are done with it.
    var onChange: (() -> Void)?, onDone: (() -> Void)?
    private let field = NSTextField(), add = Pill("Add", .primary, size: 12.5), box = Box()
    private static let row: CGFloat = 32, gap: CGFloat = 8, most: CGFloat = 200

    /// `width` across the panel, with `side` free on both sides. Its height is what it needs.
    init(width: CGFloat, side: CGFloat) {
        super.init(frame: .zero)
        let wide = width - 2 * side
        box.frame = CGRect(x: side, y: 0, width: wide, height: 46)
        addSubview(box)
        (field.isBordered, field.drawsBackground, field.focusRingType, field.font, field.textColor) = (false, false, .none, Sky.round(14, .medium), Sky.ink)
        field.placeholderAttributedString = NSAttributedString(string: "A name or a word", attributes: [.font: Sky.round(14, .medium), .foregroundColor: Sky.soft.withAlphaComponent(0.8)])
        field.setAccessibilityLabel("A name or a word")
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.frame = CGRect(x: side + 14, y: 13, width: wide - 14 - 88, height: 20)
        field.delegate = self
        addSubview(field)
        add.pressed = { [weak self] in self?.take() }
        add.place = CGRect(x: side + wide - 74, y: 7, width: 66, height: 33)
        addSubview(add)

        var y: CGFloat = 46 + 14
        let own = Names.own
        if own.isEmpty {
            let hint = Sky.label("Fix a name I typed and it turns up here.", .systemFont(ofSize: 12.5), Sky.soft)
            hint.frame = CGRect(x: side, y: y + 4, width: wide, height: 18)
            addSubview(hint)
            y += 26 + 10
        } else {
            // The blocks wrap like words, and scroll when there are many.
            let sheet = Flipped(), scroll = NSScrollView()
            var x = side, down: CGFloat = 4
            for name in own {
                let block = Pill(name + "  ×", .block, size: 12.5), long = min(block.fitting, wide)
                if x > side, x + long > side + wide { (x, down) = (side, down + Self.row + Self.gap) }
                block.setAccessibilityLabel("Forget \(name)")
                block.pressed = { [weak self] in Names.remove(name); self?.onChange?() }
                block.place = CGRect(x: x, y: down, width: long, height: Self.row)
                sheet.addSubview(block)
                x += long + Self.gap
            }
            sheet.frame = CGRect(x: 0, y: 0, width: width, height: down + Self.row + 12)
            scroll.frame = CGRect(x: 0, y: y, width: width, height: min(sheet.frame.height, Self.most))
            (scroll.drawsBackground, scroll.hasVerticalScroller, scroll.scrollerStyle, scroll.autohidesScrollers) = (false, true, .overlay, true)
            scroll.documentView = sheet
            addSubview(scroll)
            y += scroll.frame.height + 6
        }

        let learn = Switch("Learn when I fix a name", { Names.learning }) { Names.learning = $0 }
        let plate = Plate([Plate.Row(whole: learn)])
        plate.frame = CGRect(x: side, y: y, width: wide, height: Plate.height(1))
        addSubview(plate)
        y += Plate.height(1) + 14

        let done = Pill("Done", .block, size: 14)
        done.pressed = { [weak self] in self?.onDone?() }
        done.place = CGRect(x: side, y: y, width: wide, height: 42)
        addSubview(done)
        frame.size = CGSize(width: width, height: y + 42)
    }
    required init?(coder: NSCoder) { nil }

    func focus() { window?.makeFirstResponder(field) }

    private func take() {
        guard Names.add(field.stringValue) else { return focus() }
        onChange?()
    }

    func control(_: NSControl, textView _: NSTextView, doCommandBy command: Selector) -> Bool {
        guard command == #selector(insertNewline) else { return false }
        add.performClick(nil)
        return true
    }

    private final class Box: Flipped { override func draw(_: NSRect) { Sky.box(bounds, 15, Sky.card.withAlphaComponent(0.8)) } }
}
