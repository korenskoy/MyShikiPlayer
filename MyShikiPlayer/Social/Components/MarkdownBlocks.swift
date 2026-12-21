import AppKit
import SwiftUI

// MARK: - Markdown blocks

/// Markdown heading: levels 1…5 map to descending font sizes/weights.
struct HeadingBlock: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.formattedBodyContext) private var ctx
    let level: Int
    let text: String

    private var headingFont: Font {
        switch level {
        case 1: return .dsTitle(24, weight: .heavy)
        case 2: return .dsTitle(19, weight: .bold)
        case 3: return .dsTitle(16, weight: .semibold)
        case 4: return .dsBody(14, weight: .semibold)
        default: return .dsBody(13, weight: .semibold)
        }
    }

    var body: some View {
        InlineFlow(
            inlines: ShikimoriText.parseInlinesCached(text),
            accent: theme.accent,
            baseColor: theme.fg,
            resolvers: ctx.resolvers
        )
        .font(headingFont)
        .foregroundStyle(theme.fg)
        .padding(.top, level <= 2 ? 6 : 2)
    }
}

/// Markdown `> quote` — light-grey inset, no author header (BBCode `[quote]`
/// covers the case with a known author separately).
struct MarkdownQuoteBlock: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.formattedBodyContext) private var ctx
    let text: String
    let font: Font
    let lineSpacing: CGFloat

    var body: some View {
        InlineFlow(
            inlines: ShikimoriText.parseInlinesCached(text),
            accent: theme.accent,
            baseColor: theme.fg3,
            resolvers: ctx.resolvers
        )
        .font(font)
        .foregroundStyle(theme.fg3)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(theme.chipBg.opacity(0.6))
        )
    }
}

/// Fenced code block: monospaced text on a dark surface, optional language
/// label in the top-right corner.
struct CodeBlock: View {
    @Environment(\.appTheme) private var theme
    let language: String?
    let text: String

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Text(text)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(theme.fg)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(theme.fg.opacity(0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(theme.line, lineWidth: 1)
                )
            if let lang = language, !lang.isEmpty {
                Text(lang.uppercased())
                    .font(.dsMono(9, weight: .semibold))
                    .tracking(1)
                    .foregroundStyle(theme.fg3)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        Capsule().fill(theme.bg)
                    )
                    .padding(8)
            }
        }
    }
}

/// `<img>` and `<a class="b-image">` from `html_body` both arrive here as
/// a resolved URL. We fetch through `ImageCacheStore` so a successful load
/// is memoised on disk + memory (the cache shared with avatars / posters);
/// fall back to a chip-link when the image refuses to decode.
struct ImageBlock: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.formattedBodyContext) private var ctx
    let url: URL

    @State private var image: NSImage?
    @State private var didFail: Bool = false

    var body: some View {
        Group {
            if let image {
                // Left-align the rendered image: an HStack with a trailing
                // Spacer keeps the image at its natural fitted size while
                // the row consumes the remaining body width. Using
                // `.frame(maxWidth: .infinity, alignment: .leading)` on the
                // image itself would expand the *clipShape* rectangle to
                // full body width even when the picture is portrait.
                HStack(alignment: .top, spacing: 0) {
                    let rendered = Image(nsImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 360)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                    if let onOpen = ctx.onOpenImageURL {
                        rendered
                            .contentShape(Rectangle())
                            .onTapGesture { onOpen(url) }
                            .help("Открыть в полном размере")
                    } else {
                        rendered
                    }
                    Spacer(minLength: 0)
                }
            } else if didFail {
                chip(label: "🖼  \(url.absoluteString)", url: url)
            } else {
                placeholder(text: "Загрузка изображения…")
            }
        }
        .task(id: url) {
            await load()
        }
    }

    private func load() async {
        if let loaded = await ImageCacheStore.shared.image(for: url) {
            image = loaded
            didFail = false
        } else {
            image = nil
            didFail = true
        }
    }

    private func placeholder(text: String) -> some View {
        Text(text)
            .font(.dsBody(11))
            .foregroundStyle(theme.fg3)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(theme.chipBg.opacity(0.6))
            )
    }

    @ViewBuilder
    private func chip(label: String, url: URL?) -> some View {
        Button {
            // Mirror the parser's allowlist: only open http(s)/mailto. The
            // chip URL is partly built from user-supplied content (failure
            // path of `[img]URL[/img]`), so this is not just defence-in-depth.
            if let url, ShikimoriText.isSafeExternalURL(url) {
                NSWorkspace.shared.open(url)
            }
        } label: {
            Text(label)
                .font(.dsBody(11, weight: .medium))
                .foregroundStyle(theme.accent)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(theme.chipBg)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(theme.line, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .disabled(url == nil)
    }
}

/// Markdown unordered list. Bullets are rendered as accent dots; each item
/// runs through the regular inline parser, so `[anime=…]` / smileys still
/// resolve inside list items.
struct BulletList: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.formattedBodyContext) private var ctx
    let items: [String]
    let font: Font
    let lineSpacing: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("•")
                        .font(font)
                        .foregroundStyle(theme.accent)
                    InlineFlow(
                        inlines: ShikimoriText.parseInlinesCached(item),
                        accent: theme.accent,
                        baseColor: theme.fg2,
                        resolvers: ctx.resolvers
                    )
                    .font(font)
                    .foregroundStyle(theme.fg2)
                }
            }
        }
    }
}
