import AppKit

/// Word-by-word text: one layer per word, so a new word can fade in and an old one is never redrawn.
@MainActor final class Words {
    private struct Word { var text: String, key: String, layer: CATextLayer, width: CGFloat, advance: CGFloat, line = 0, x: CGFloat = 0 }

    let layer = CALayer()
    var scale: CGFloat = 2
    var color: CGColor { didSet { for i in words.indices { draw(i) } } }
    /// A soft glow behind the letters, to read on any backdrop.
    var halo: CGColor? { didSet { for i in words.indices { draw(i) } } }
    /// Older lines beyond this many scroll away upwards.
    var maxLines = Int.max
    private(set) var lines = 0
    private var words: [Word] = []
    private let font: NSFont, kern: CGFloat, leading: CGFloat, width: CGFloat, centred: Bool, dim: Float

    /// `dim` is the opacity a new word starts from.
    init(_ font: NSFont, _ color: CGColor, leading: CGFloat, width: CGFloat, kern: CGFloat = 0, centred: Bool = false, dim: Float = 0) {
        (self.font, self.color, self.leading, self.width) = (font, color, leading, width)
        (self.kern, self.centred, self.dim) = (kern, centred, dim)
        layer.actions = Motion.abrupt
    }

    var isEmpty: Bool { words.isEmpty }
    /// Left edge of the first word and right edge of the last, with their lines.
    var ends: (start: CGPoint, end: CGPoint)? {
        guard let first = words.first(where: { $0.line >= lines - maxLines }), let last = words.last else { return nil }
        let top = max(lines - maxLines, 0)
        return (CGPoint(x: first.x, y: CGFloat(first.line - top) * leading), CGPoint(x: last.x + last.width, y: CGFloat(last.line - top) * leading))
    }

    /// Replaces the text. Words that were already there keep their layer and do not fade again.
    func set(_ text: String, fade: Bool = true) {
        let pieces = split(text), keys = pieces.map(Self.key), old = words
        var kept = Array(old.indices)
        var fresh = Set<Int>()
        for change in keys.difference(from: old.map(\.key)) {
            switch change {
            case .remove(let i, _, _): kept.removeAll { $0 == i }; old[i].layer.removeFromSuperlayer()
            case .insert(let i, _, _): fresh.insert(i)
            }
        }
        var survivors = kept.makeIterator()
        words = pieces.indices.map { i in
            guard !fresh.contains(i), let j = survivors.next() else { return make(pieces[i], fade: fade) }
            return old[j]
        }
        for i in pieces.indices where words[i].text != pieces[i] { retext(i, pieces[i]) }
        let wasX = lines == 1 ? old[0].x : nil
        arrange(from: 0)
        if let wasX, lines == 1, !Motion.reduced { slide(from: wasX - words[0].x) }
    }

    /// A centred line moves over as one when it grows, new words included.
    private func slide(from offset: CGFloat) {
        let key = "sublayerTransform.translation.x"
        let now = layer.presentation()?.value(forKeyPath: key) as? CGFloat ?? 0
        layer.animate(key, from: now + offset, to: CGFloat(0), 0.16)
    }

    func clear() {
        for word in words { word.layer.removeFromSuperlayer() }
        (words, lines) = ([], 0)
    }

    /// Cuts text wherever a line may break; spaces and newlines stay on the end of each piece.
    func split(_ text: String) -> [String] {
        let string = text as NSString
        let tokens = CFStringTokenizerCreate(nil, string, CFRange(location: 0, length: string.length), kCFStringTokenizerUnitLineBreak, nil)
        var pieces: [String] = []
        while CFStringTokenizerAdvanceToNextToken(tokens) != [] {
            let range = CFStringTokenizerGetCurrentTokenRange(tokens)
            var rest = string.substring(with: NSRange(location: range.location, length: range.length))
            // A long link or path has no break: cut it where the line ends.
            while (rest as NSString).length > 12, measure(rest).width > width {
                let setter = CTTypesetterCreateWithAttributedString(styled(rest))
                let fit = max(CTTypesetterSuggestClusterBreak(setter, 0, Double(width)), 1)
                pieces.append((rest as NSString).substring(to: fit))
                rest = (rest as NSString).substring(from: fit)
            }
            pieces.append(rest)
        }
        return pieces
    }

    /// Case and punctuation do not make it a different word.
    private static func key(_ piece: String) -> String {
        let key = piece.lowercased().filter { $0.isLetter || $0.isNumber }
        return key.isEmpty ? piece : key
    }

    private func styled(_ text: String) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.font: font, .kern: kern, .foregroundColor: color])
    }

    private func measure(_ text: String) -> (width: CGFloat, advance: CGFloat) {
        let line = CTLineCreateWithAttributedString(styled(text.trimmingCharacters(in: .newlines)))
        let advance = CTLineGetTypographicBounds(line, nil, nil, nil)
        return (advance - CTLineGetTrailingWhitespaceWidth(line), advance)
    }

    private func make(_ piece: String, fade: Bool) -> Word {
        let text = CATextLayer()
        text.actions = Motion.abrupt
        let size = measure(piece)
        words.append(Word(text: piece, key: Self.key(piece), layer: text, width: size.width, advance: size.advance, line: -1))
        draw(words.count - 1)
        layer.addSublayer(text)
        if fade {
            text.opacity = dim
            text.animate("opacity", to: Float(1))
        }
        return words.removeLast()
    }

    private func retext(_ i: Int, _ piece: String) {
        (words[i].text, words[i].key) = (piece, Self.key(piece))
        (words[i].width, words[i].advance) = measure(piece)
        draw(i)
    }

    private func draw(_ i: Int) {
        Motion.still {
            let word = words[i]
            word.layer.contentsScale = scale
            word.layer.string = styled(word.text.trimmingCharacters(in: .whitespacesAndNewlines))
            word.layer.shadowColor = halo
            word.layer.shadowOpacity = halo == nil ? 0 : 0.75
            word.layer.shadowOffset = .zero
            word.layer.shadowRadius = 4
            word.layer.bounds.size = CGSize(width: ceil(word.width) + 2, height: leading)
        }
    }

    private func arrange(from first: Int) {
        guard !words.isEmpty else { lines = 0; return }
        var x: CGFloat = 0, line = 0
        if first > 0 {
            let before = words[first - 1]
            (x, line) = before.text.last!.isNewline ? (0, before.line + 1) : (before.x + before.advance, before.line)
        }
        var placed: [(x: CGFloat, line: Int)] = []
        for word in words[first...] {
            if x > 0, x + word.width > width + 0.5 { (x, line) = (0, line + 1) }
            placed.append((x, line))
            x += word.advance
            if word.text.last?.isNewline == true { (x, line) = (0, line + 1) }
        }
        lines = placed.last!.line + 1
        if centred {
            var i = 0
            while i < placed.count {
                let end = placed[i...].firstIndex { $0.line != placed[i].line } ?? placed.count
                let slack = (width - placed[end - 1].x - words[first + end - 1].width) / 2
                for j in i..<end { placed[j].x += slack }
                i = end
            }
        }
        let top = max(lines - maxLines, 0), drop = ((leading - font.ascender + font.descender) / 2 * scale).rounded() / scale
        for (offset, spot) in placed.enumerated() {
            let i = first + offset, word = words[i]
            let y = CGFloat(spot.line - top) * leading + drop
            Motion.still {
                word.layer.position = CGPoint(x: (spot.x * scale).rounded() / scale + word.layer.bounds.width / 2, y: y + leading / 2)
                word.layer.isHidden = spot.line < top
            }
            (words[i].x, words[i].line) = (spot.x, spot.line)
        }
    }
}
