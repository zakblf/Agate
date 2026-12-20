#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// LaTeX as a line of text: Greek letters, operators and arrows as their
/// symbols, `x^2` and `a_i` raised and lowered, `\frac{a}{b}` as `a/b`,
/// `\sqrt{x}` as `√x`, letters in italic and names upright, as math is
/// set. Not a typesetter: what a note's formulas mostly hold reads right,
/// on one line, the same on the Mac and the iPhone.
@MainActor
enum MathText {
    /// `latex` set at `size`.
    static func render(_ latex: String, size: CGFloat, color: PlatformColor = MarkdownStyler.textColor) -> NSAttributedString {
        var parser = Parser(text: Array(latex), size: size, color: color)
        let result = NSMutableAttributedString()
        while !parser.isAtEnd { result.append(parser.atom(level: 0)) }
        return result
    }

    @MainActor
    private struct Parser {
        let text: [Character]
        let size: CGFloat
        let color: PlatformColor
        var index = 0

        var isAtEnd: Bool { index >= text.count }

        init(text: [Character], size: CGFloat, color: PlatformColor) {
            self.text = text
            self.size = size
            self.color = color
        }

        // MARK: Fonts

        /// A level of raising or lowering, set smaller.
        private func scale(_ level: Int) -> CGFloat { level == 0 ? 1 : (level == 1 ? 0.72 : 0.6) }

        private func font(level: Int, italic: Bool = false, bold: Bool = false) -> PlatformFont {
            let base = PlatformFont.systemFont(ofSize: size * scale(level))
            #if os(macOS)
            let serif = base.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: base.pointSize) } ?? base
            #else
            let serif = base.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: base.pointSize) } ?? base
            #endif
            return MarkdownStyler.adding(bold: bold, italic: italic, to: serif)
        }

        private func string(_ text: String, level: Int, italic: Bool = false, bold: Bool = false) -> NSAttributedString {
            NSAttributedString(string: text, attributes: [.font: font(level: level, italic: italic, bold: bold), .foregroundColor: color])
        }

        /// Plain characters: letters in italic, the rest upright.
        private func characters(_ text: String, level: Int, bold: Bool = false) -> NSAttributedString {
            let result = NSMutableAttributedString()
            for character in text {
                result.append(string(String(character), level: level, italic: character.isLetter && !bold, bold: bold))
            }
            return result
        }

        // MARK: Reading

        private mutating func skipSpaces() {
            while index < text.count, text[index] == " " { index += 1 }
        }

        /// `{...}` read as its own formula, or the next single atom.
        private mutating func argument(level: Int) -> NSAttributedString {
            skipSpaces()
            guard index < text.count else { return NSAttributedString() }
            if text[index] == "{" {
                index += 1
                let result = NSMutableAttributedString()
                while index < text.count, text[index] != "}" { result.append(atom(level: level)) }
                index += 1
                return result
            }
            return atom(level: level)
        }

        /// The raw text of `{...}`, for `\text{}` and the like.
        private mutating func rawArgument() -> String {
            skipSpaces()
            guard index < text.count, text[index] == "{" else {
                guard index < text.count else { return "" }
                index += 1
                return String(text[index - 1])
            }
            var depth = 0
            var result = ""
            while index < text.count {
                let character = text[index]
                index += 1
                if character == "{" { depth += 1; if depth == 1 { continue } }
                if character == "}" { depth -= 1; if depth == 0 { break } }
                result.append(character)
            }
            return result
        }

        private mutating func command() -> String {
            var name = ""
            if index < text.count, !text[index].isLetter {
                name = String(text[index])
                index += 1
                return name
            }
            while index < text.count, text[index].isLetter {
                name.append(text[index])
                index += 1
            }
            return name
        }

        /// One element of the formula, with what raises or lowers it.
        mutating func atom(level: Int) -> NSAttributedString {
            let base = NSMutableAttributedString(attributedString: nucleus(level: level))
            while index < text.count, text[index] == "^" || text[index] == "_" {
                let up = text[index] == "^"
                index += 1
                let script = NSMutableAttributedString(attributedString: argument(level: min(level + 1, 2)))
                let offset = size * scale(level) * (up ? 0.38 : -0.18)
                script.enumerateAttribute(.baselineOffset, in: NSRange(location: 0, length: script.length)) { value, range, _ in
                    script.addAttribute(.baselineOffset, value: ((value as? CGFloat) ?? 0) + offset, range: range)
                }
                base.append(script)
            }
            return base
        }

        private mutating func nucleus(level: Int) -> NSAttributedString {
            let character = text[index]
            switch character {
            case "\\":
                index += 1
                return commandText(command(), level: level)
            case "{":
                return argument(level: level)
            case "}":
                index += 1
                return NSAttributedString()
            case " ":
                index += 1
                return NSAttributedString()
            case "-", "+", "=", "<", ">":
                index += 1
                // Spaced in the line, tight in a raised or lowered part.
                let symbol = character == "-" ? "−" : String(character)
                return string(level == 0 ? " \(symbol) " : symbol, level: level)
            case "'":
                index += 1
                return string("′", level: level)
            case "&":
                index += 1
                return string(" ", level: level)
            default:
                index += 1
                return characters(String(character), level: level)
            }
        }

        private mutating func commandText(_ name: String, level: Int) -> NSAttributedString {
            if let symbol = Self.symbols[name] {
                let spaced = Self.relations.contains(name) && level == 0 ? " \(symbol) " : symbol
                return string(spaced, level: level, italic: Self.greek.contains(name) && name.first?.isLowercase == true)
            }
            switch name {
            case "frac", "dfrac", "tfrac":
                let numerator = argument(level: level)
                let denominator = argument(level: level)
                let result = NSMutableAttributedString(attributedString: wrapped(numerator, level: level))
                result.append(string("/", level: level))
                result.append(wrapped(denominator, level: level))
                return result
            case "sqrt":
                skipSpaces()
                var root = ""
                if index < text.count, text[index] == "[" {
                    index += 1
                    while index < text.count, text[index] != "]" { root.append(text[index]); index += 1 }
                    index += 1
                }
                let result = NSMutableAttributedString()
                if !root.isEmpty { result.append(string(Self.superscript(root), level: level)) }
                result.append(string("√", level: level))
                result.append(wrapped(argument(level: level), level: level))
                return result
            case "text", "textrm", "mathrm", "operatorname", "textit", "mbox":
                return string(rawArgument(), level: level, italic: name == "textit")
            case "mathbf", "textbf", "boldsymbol", "bm":
                return characters(rawArgument(), level: level, bold: true)
            case "mathbb":
                let letters = rawArgument()
                return string(String(letters.map { Self.doubleStruck[$0] ?? $0 }), level: level)
            case "mathcal", "mathit", "mathsf", "mathtt", "emph":
                return argument(level: level)
            case "hat", "bar", "vec", "dot", "ddot", "tilde", "overline", "widehat", "widetilde":
                let mark = ["hat": "\u{302}", "widehat": "\u{302}", "bar": "\u{304}", "overline": "\u{305}", "vec": "\u{20D7}",
                            "dot": "\u{307}", "ddot": "\u{308}", "tilde": "\u{303}", "widetilde": "\u{303}"][name] ?? ""
                let inner = NSMutableAttributedString(attributedString: argument(level: level))
                inner.append(string(mark, level: level))
                return inner
            case "left", "right", "big", "Big", "bigg", "Bigg", "bigl", "bigr", "Bigl", "Bigr", "displaystyle", "limits", "nolimits":
                // The size of a bracket: the bracket itself follows.
                if index < text.count, text[index] == "." { index += 1 }
                return NSAttributedString()
            case ",", ":", ";", ">":
                return string("\u{2009}", level: level)
            case "!":
                return NSAttributedString()
            case "quad":
                return string("\u{2003}", level: level)
            case "qquad":
                return string("\u{2003}\u{2003}", level: level)
            case " ":
                return string(" ", level: level)
            case "\\":
                return string("  ", level: level)
            case "begin", "end":
                _ = rawArgument()
                return string(name == "begin" ? "" : " ", level: level)
            default:
                if Self.functions.contains(name) { return string(name, level: level) }
                // Unknown: its name, upright, as a function.
                return string(name, level: level)
            }
        }

        /// `x` alone, `(a + b)` when it holds more than one element.
        private func wrapped(_ text: NSAttributedString, level: Int) -> NSAttributedString {
            let plain = text.string.trimmingCharacters(in: .whitespaces)
            guard plain.count > 1, !plain.allSatisfy({ $0.isNumber || $0 == "." }), !plain.allSatisfy(\.isLetter) else { return text }
            let result = NSMutableAttributedString(attributedString: string("(", level: level))
            result.append(text)
            result.append(string(")", level: level))
            return result
        }

        // MARK: Tables

        static let greek: Set<String> = [
            "alpha", "beta", "gamma", "delta", "epsilon", "varepsilon", "zeta", "eta", "theta", "vartheta", "iota", "kappa",
            "lambda", "mu", "nu", "xi", "pi", "varpi", "rho", "varrho", "sigma", "varsigma", "tau", "upsilon", "phi", "varphi",
            "chi", "psi", "omega",
        ]

        static let relations: Set<String> = [
            "leq", "le", "geq", "ge", "neq", "ne", "approx", "equiv", "sim", "simeq", "cong", "propto", "to", "rightarrow",
            "leftarrow", "Rightarrow", "Leftarrow", "Leftrightarrow", "leftrightarrow", "iff", "implies", "mapsto", "in",
            "notin", "subset", "subseteq", "supset", "supseteq", "cup", "cap", "times", "cdot", "div", "pm", "mp", "ll", "gg",
            "land", "lor", "wedge", "vee", "oplus", "otimes", "circ", "perp", "parallel", "mid", "longrightarrow", "longleftarrow",
            "gets", "ast", "star", "setminus",
        ]

        static let functions: Set<String> = [
            "sin", "cos", "tan", "cot", "sec", "csc", "arcsin", "arccos", "arctan", "sinh", "cosh", "tanh", "log", "ln", "lg",
            "exp", "lim", "liminf", "limsup", "max", "min", "sup", "inf", "det", "dim", "ker", "deg", "gcd", "arg", "Pr", "mod",
        ]

        static let symbols: [String: String] = [
            "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ", "epsilon": "ϵ", "varepsilon": "ε", "zeta": "ζ", "eta": "η",
            "theta": "θ", "vartheta": "ϑ", "iota": "ι", "kappa": "κ", "lambda": "λ", "mu": "μ", "nu": "ν", "xi": "ξ", "pi": "π",
            "varpi": "ϖ", "rho": "ρ", "varrho": "ϱ", "sigma": "σ", "varsigma": "ς", "tau": "τ", "upsilon": "υ", "phi": "ϕ",
            "varphi": "φ", "chi": "χ", "psi": "ψ", "omega": "ω",
            "Gamma": "Γ", "Delta": "Δ", "Theta": "Θ", "Lambda": "Λ", "Xi": "Ξ", "Pi": "Π", "Sigma": "Σ", "Upsilon": "Υ",
            "Phi": "Φ", "Psi": "Ψ", "Omega": "Ω",
            "cdot": "·", "times": "×", "div": "÷", "pm": "±", "mp": "∓", "leq": "≤", "le": "≤", "geq": "≥", "ge": "≥",
            "neq": "≠", "ne": "≠", "approx": "≈", "equiv": "≡", "sim": "∼", "simeq": "≃", "cong": "≅", "propto": "∝",
            "ll": "≪", "gg": "≫", "infty": "∞", "partial": "∂", "nabla": "∇", "sum": "∑", "prod": "∏", "coprod": "∐",
            "int": "∫", "iint": "∬", "iiint": "∭", "oint": "∮", "to": "→", "rightarrow": "→", "leftarrow": "←", "gets": "←",
            "Rightarrow": "⇒", "Leftarrow": "⇐", "Leftrightarrow": "⇔", "leftrightarrow": "↔", "iff": "⟺", "implies": "⟹",
            "mapsto": "↦", "longrightarrow": "⟶", "longleftarrow": "⟵", "uparrow": "↑", "downarrow": "↓",
            "in": "∈", "notin": "∉", "ni": "∋", "subset": "⊂", "subseteq": "⊆", "supset": "⊃", "supseteq": "⊇",
            "cup": "∪", "cap": "∩", "setminus": "∖", "emptyset": "∅", "varnothing": "∅", "forall": "∀", "exists": "∃",
            "nexists": "∄", "neg": "¬", "lnot": "¬", "land": "∧", "wedge": "∧", "lor": "∨", "vee": "∨", "oplus": "⊕",
            "otimes": "⊗", "circ": "∘", "bullet": "•", "ast": "∗", "star": "⋆", "perp": "⊥", "parallel": "∥", "mid": "|",
            "ldots": "…", "dots": "…", "cdots": "⋯", "vdots": "⋮", "ddots": "⋱", "angle": "∠", "degree": "°", "prime": "′",
            "hbar": "ℏ", "ell": "ℓ", "Re": "ℜ", "Im": "ℑ", "aleph": "ℵ", "langle": "⟨", "rangle": "⟩", "lfloor": "⌊",
            "rfloor": "⌋", "lceil": "⌈", "rceil": "⌉", "{": "{", "}": "}", "%": "%", "$": "$", "#": "#", "_": "_", "&": "&",
            "|": "‖", "lvert": "|", "rvert": "|", "vert": "|", "lVert": "‖", "rVert": "‖", "Vert": "‖", "backslash": "\\",
            "therefore": "∴", "because": "∵", "top": "⊤", "bot": "⊥", "square": "□", "triangle": "△", "checkmark": "✓",
        ]

        static let doubleStruck: [Character: Character] = [
            "R": "ℝ", "N": "ℕ", "Z": "ℤ", "Q": "ℚ", "C": "ℂ", "P": "ℙ", "E": "𝔼", "H": "ℍ", "1": "𝟙",
        ]

        static func superscript(_ text: String) -> String {
            let map: [Character: Character] = ["0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷",
                                               "8": "⁸", "9": "⁹", "n": "ⁿ", "i": "ⁱ"]
            return String(text.map { map[$0] ?? $0 })
        }
    }
}
