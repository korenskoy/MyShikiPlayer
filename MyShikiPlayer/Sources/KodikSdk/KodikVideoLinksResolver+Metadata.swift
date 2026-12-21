import Foundation

extension KodikVideoLinksResolver {
    /// Compiled regexes are reused across resolve calls — `NSRegularExpression`
    /// init is non-trivial and the resolver gets invoked once per episode +
    /// once per studio switch.
    enum Regex {
        static let playerSingleJS: NSRegularExpression? = try? NSRegularExpression(
            pattern: #"src="(?<link>/assets/js/app\.player_single\.[a-z0-9]+\.js)""#,
            options: [.caseInsensitive]
        )
        static let videoInfoEndpointB64: NSRegularExpression? = try? NSRegularExpression(
            pattern: #"type:"POST",url:atob\("(?<b64str>[^"]+)"\)"#,
            options: [.caseInsensitive]
        )
        static let parseSkipButtons: NSRegularExpression? = try? NSRegularExpression(
            pattern: #"parseSkipButtons?\("(?<data>[^"]+)"\s*,\s*"(?<type>[^"]+)"\)"#,
            options: [.caseInsensitive]
        )
        static let kodikLink: NSRegularExpression? = try? NSRegularExpression(
            pattern: #"^(?:https?:)?\/\/(?<host>[a-z0-9\.-]+\.[a-z]+)\/"#
                + #"(?<type>[a-z]+)\/(?<id>\d+)\/(?<hash>[0-9a-z]+)\/(?<quality>\d+p)(?:.*)$"#,
            options: [.caseInsensitive]
        )
    }

    /// Parses Kodik's `parseSkipButtons("00:00-01:30,21:00-22:30","...")`
    /// payload. With two pairs, the first is the opening and the second is
    /// the ending; extra pairs are ignored. With a single pair, we don't know
    /// the episode duration here, so we use a positional heuristic: a range
    /// that starts past `singleRangeOpeningCutoffSeconds` (5 min) cannot be
    /// an opening — anime openings always sit at the very start of the
    /// episode — so it is classified as the ending. This restores the
    /// historical behaviour for shows that only mark the ending.
    /// Pairs with `start >= end` are dropped as invalid.
    static func parseSkipRanges(
        from page: String
    ) -> (opening: ClosedRange<Double>?, ending: ClosedRange<Double>?) {
        guard let data = staticFirstMatch(
            in: page,
            regex: Regex.parseSkipButtons,
            group: "data"
        ) else {
            return (nil, nil)
        }
        let pairs = data
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .prefix(2)
        let parsed: [ClosedRange<Double>] = pairs.compactMap { token in
            let parts = token.split(separator: "-")
            guard parts.count == 2,
                  let start = parseTimeToken(String(parts[0])),
                  let end = parseTimeToken(String(parts[1])),
                  end > start else {
                return nil
            }
            return start...end
        }
        if parsed.count >= 2 {
            return (parsed[0], parsed[1])
        }
        guard let only = parsed.first else {
            return (nil, nil)
        }
        if only.lowerBound >= singleRangeOpeningCutoffSeconds {
            return (nil, only)
        }
        return (only, nil)
    }

    /// Anime openings start at 0:00 (sometimes after a brief cold-open of
    /// well under a minute) and never extend past 5 minutes. A single-pair
    /// payload starting later than this cutoff is therefore an ending.
    private static let singleRangeOpeningCutoffSeconds: Double = 300

    static func parseTimeToken(_ value: String) -> Double? {
        let token = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { return nil }

        if !token.contains(":") {
            return Double(token)
        }

        let chunks = token.split(separator: ":").map(String.init)
        guard chunks.count == 2 || chunks.count == 3 else { return nil }
        let numbers = chunks.compactMap { Double($0) }
        guard numbers.count == chunks.count else { return nil }

        if numbers.count == 2 {
            let minutes = numbers[0]
            let seconds = numbers[1]
            return (minutes * 60) + seconds
        }

        let hours = numbers[0]
        let minutes = numbers[1]
        let seconds = numbers[2]
        return (hours * 3600) + (minutes * 60) + seconds
    }

    struct ParsedKodikLink {
        let host: String
        let type: String
        let id: String
        let hash: String
    }

    func normalizeKodikLink(_ input: String) -> String {
        if input.hasPrefix("//") { return "https:\(input)" }
        if input.hasPrefix("http://") || input.hasPrefix("https://") { return input }
        return "https://kodikplayer.com\(input.hasPrefix("/") ? "" : "/")\(input)"
    }

    func parseKodikLink(_ link: String) throws -> ParsedKodikLink {
        let normalized = normalizeKodikLink(link)
        guard let regex = Regex.kodikLink else {
            throw KodikSourceError.parse("invalid kodik player link")
        }
        let ns = normalized as NSString
        guard let m = regex.firstMatch(in: normalized, range: NSRange(location: 0, length: ns.length)) else {
            throw KodikSourceError.parse("invalid kodik player link")
        }

        func g(_ name: String) -> String {
            let range = m.range(withName: name)
            if range.location == NSNotFound { return "" }
            return ns.substring(with: range)
        }

        return ParsedKodikLink(host: g("host"), type: g("type"), id: g("id"), hash: g("hash"))
    }

    func firstMatch(in text: String, regex: NSRegularExpression?, group: String) -> String? {
        Self.staticFirstMatch(in: text, regex: regex, group: group)
    }

    static func staticFirstMatch(in text: String, regex: NSRegularExpression?, group: String) -> String? {
        guard let regex else { return nil }
        let ns = text as NSString
        guard let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        let range = m.range(withName: group)
        guard range.location != NSNotFound else { return nil }
        return ns.substring(with: range)
    }

}
