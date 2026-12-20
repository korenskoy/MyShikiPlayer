import Foundation
import SwiftSoup

enum ReleaseNotesFormatter {
    static func plainText(from html: String?, version: String? = nil) -> String {
        guard let html, !html.isEmpty,
              let document = try? SwiftSoup.parseBodyFragment(String(html.prefix(65_536))),
              let body = document.body() else { return "" }

        if let version, let first = body.children().first(), ["h1", "h2", "h3"].contains(first.tagName()),
           let title = try? first.text(), ["Что нового в v\(version)", "Что нового в \(version)"].contains(title) {
            try? first.remove()
        }

        let notes = render(body, depth: 0)
            .replacingOccurrences(of: #" *\n *"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return notes.count > 4_000 ? String(notes.prefix(3_999)) + "…" : notes
    }

    private static func render(_ node: Node, depth: Int) -> String {
        guard depth < 48 else { return "" }

        if let text = node as? TextNode {
            return text.getWholeText().replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        }

        guard let element = node as? Element else { return "" }
        let tag = element.tagName()
        switch tag {
        case "script", "style", "template", "iframe", "noscript", "svg": return ""
        case "br": return "\n"
        case "ul", "ol":
            let items = element.children().filter { $0.tagName() == "li" }
            let lines = items.enumerated().compactMap { index, item -> String? in
                let value = render(item, depth: depth + 1).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !value.isEmpty else { return nil }

                return (tag == "ol" ? "\(index + 1). " : "• ") + value
            }
            return "\n\n" + lines.joined(separator: "\n") + "\n\n"
        default:
            let value = element.getChildNodes().map { render($0, depth: depth + 1) }.joined()
            if ["p", "div", "h1", "h2", "h3", "h4", "h5", "h6", "pre", "blockquote", "tr"].contains(tag) {
                return "\n\n" + value + "\n\n"
            }

            return value
        }
    }
}
