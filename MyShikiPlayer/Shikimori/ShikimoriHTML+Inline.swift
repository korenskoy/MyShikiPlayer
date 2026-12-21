import Foundation
import SwiftSoup

extension ShikimoriHTML {
    // MARK: - Inline walker

    static func walkInline(
        _ node: Node,
        into inlines: inout [ShikimoriText.Inline],
        style: ShikimoriText.InlineStyle?
    ) {
        if let text = node as? TextNode {
            let s = text.getWholeText()
            guard !s.isEmpty else { return }
            if let style {
                inlines.append(.styled(text: s, style: style))
            } else {
                inlines.append(.text(s))
            }
            return
        }
        guard let element = node as? Element else { return }
        let tag = element.tagName().lowercased()
        let classes = classNames(element)

        switch tag {
        case "br":
            inlines.append(.text("\n"))
        case "b", "strong":
            recurseStyled(element, into: &inlines, style: style) { $0.bold = true }
        case "i", "em":
            recurseStyled(element, into: &inlines, style: style) { $0.italic = true }
        case "u":
            recurseStyled(element, into: &inlines, style: style) { $0.underline = true }
        case "s", "strike", "del":
            // Inside `<a class="b-mention">` Shikimori uses <s>@</s> for the
            // visible "@" prefix. The mention handler emits "@nick" itself,
            // so we drop this <s> to avoid a double-prefix.
            if isInsideMention(element) { return }
            recurseStyled(element, into: &inlines, style: style) { $0.strikethrough = true }
        case "a":
            handleAnchor(element, classes: classes, into: &inlines)
        case "img":
            handleImg(element, classes: classes, into: &inlines)
        case "code":
            let inner = (try? element.text()) ?? ""
            if !inner.isEmpty { inlines.append(.inlineCode(inner)) }
        case "div" where classes.contains("b-replies"):
            handleReplies(element, into: &inlines)
        case "div", "span", "p":
            // Transparent — recurse into children with same style.
            recurseInlines(element, into: &inlines, style: style)
        default:
            // Unknown inline tag — preserve content by recursing.
            recurseInlines(element, into: &inlines, style: style)
        }
    }

    private static func recurseInlines(
        _ element: Element,
        into inlines: inout [ShikimoriText.Inline],
        style: ShikimoriText.InlineStyle?
    ) {
        for child in element.getChildNodes() {
            walkInline(child, into: &inlines, style: style)
        }
    }

    private static func recurseStyled(
        _ element: Element,
        into inlines: inout [ShikimoriText.Inline],
        style: ShikimoriText.InlineStyle?,
        mutate: (inout ShikimoriText.InlineStyle) -> Void
    ) {
        var next = style ?? ShikimoriText.InlineStyle()
        mutate(&next)
        recurseInlines(element, into: &inlines, style: next)
    }

    // MARK: - Anchor / image / replies

    private static func handleAnchor(
        _ element: Element,
        classes: Set<String>,
        into inlines: inout [ShikimoriText.Inline]
    ) {
        // Comment mention: `<a class="b-mention bubbled" data-attrs="{type:comment,id:N,userId:N,text:Nick}">`
        if classes.contains("b-mention"),
           let attrs = decodeDataAttrs(element),
           let type = attrs["type"] as? String,
           type == "comment",
           let id = attrs["id"] as? Int {
            let userId = attrs["userId"] as? Int
            inlines.append(.commentReference(commentId: id, authorId: userId))
            return
        }
        // Entity link: `<a class="bubbled b-link" data-attrs="{type:anime,id:N,name:…,russian:…}">label</a>`
        if classes.contains("b-link"),
           let attrs = decodeDataAttrs(element),
           let type = attrs["type"] as? String,
           let id = attrs["id"] as? Int {
            let label = (attrs["russian"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? (attrs["name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? ((try? element.text()).flatMap { $0.isEmpty ? nil : $0 })
                ?? "ссылка"
            if let inline = ShikimoriText.entityInline(kind: type, id: id, label: label) {
                inlines.append(inline)
                return
            }
            // Unknown entity kind — fall through to plain external link below.
        }
        guard let href = try? element.attr("href"), !href.isEmpty else { return }
        let absolute = href.hasPrefix("/") ? ShikimoriHostsStore.webOrigin() + href : href
        guard let url = URL(string: absolute), ShikimoriText.isSafeExternalURL(url) else { return }
        let label = (try? element.text()) ?? url.absoluteString
        inlines.append(.external(url: url, label: label.isEmpty ? url.absoluteString : label))
    }

    private static func handleImg(
        _ element: Element,
        classes: Set<String>,
        into inlines: inout [ShikimoriText.Inline]
    ) {
        if classes.contains("smiley") {
            // `<img class="smiley" alt=":token:" src="…">`. The token is in
            // the alt attribute; the catalog maps it to a bundled GIF.
            if let alt = try? element.attr("alt"), !alt.isEmpty {
                inlines.append(.smiley(token: alt))
            }
            return
        }
        // Inline avatars / decorative `<img>`: drop. We don't have a
        // convenient way to size random remote images mid-text without
        // breaking line-height; block-level <img> goes through walkBlock
        // separately and gets its own row.
    }

    private static func handleReplies(_ element: Element, into inlines: inout [ShikimoriText.Inline]) {
        var ids: [Int] = []
        let mentions = (try? element.getElementsByClass("b-mention").array()) ?? []
        for mention in mentions {
            if let attrs = decodeDataAttrs(mention), let id = attrs["id"] as? Int {
                ids.append(id)
            }
        }
        if !ids.isEmpty { inlines.append(.replies(ids)) }
    }

    private static func isInsideMention(_ element: Element) -> Bool {
        var cursor: Element? = element.parent()
        while let c = cursor {
            if classNames(c).contains("b-mention") { return true }
            cursor = c.parent()
        }
        return false
    }

    /// SwiftSoup returns an `OrderedSet<String>` and the call throws — wrap it
    /// once so the walkers can use a plain `Set<String>` everywhere.
    static func classNames(_ element: Element) -> Set<String> {
        guard let names = try? element.classNames() else { return [] }
        return Set(names)
    }
}
