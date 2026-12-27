import Foundation

/// The sites Encore treats in a way of their own. Messages say which one is meant.
enum Site: String, Codable, Sendable {
    case youTube, instagram, other

    init(of page: URL) {
        let host = (page.host() ?? "").lowercased()
        self = LinkParser.isYouTube(host) ? .youTube : (LinkParser.isInstagram(host) ? .instagram : .other)
    }

    /// How it reads at the start of a sentence.
    var name: String {
        switch self {
        case .youTube: return "YouTube"
        case .instagram: return "Instagram"
        case .other: return "The site"
        }
    }
}
