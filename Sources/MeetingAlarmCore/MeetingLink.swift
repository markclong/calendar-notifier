import Foundation

/// Finds a Zoom, Google Meet, or Teams link in event fields.
public enum MeetingLink {
    private static let patterns = [
        #"https://[A-Za-z0-9.-]*zoom\.us/(j|my|s|w)/[^\s<>"')]+"#,
        #"https://meet\.google\.com/[a-z]{3}-[a-z]{4}-[a-z]{3}[^\s<>"')]*"#,
        #"https://teams\.microsoft\.com/l/meetup-join/[^\s<>"')]+"#,
        #"https://teams\.live\.com/meet/[^\s<>"')]+"#,
    ]

    /// Searches fields in order; first match wins. Pattern order sets priority within a field.
    public static func find(in fields: [String?]) -> URL? {
        for field in fields.compactMap({ $0 }) where !field.isEmpty {
            for p in patterns {
                if let r = field.range(of: p, options: .regularExpression),
                   let url = URL(string: String(field[r])) {
                    return url
                }
            }
        }
        return nil
    }
}
