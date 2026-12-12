import Foundation

struct Culprit: Codable, Hashable, Identifiable {
    var id: String { name }
    let name: String
    let cpu: Double          // average % of one core over the incident window
    let memory: Int64
    let writes: Int64        // bytes written over the window
    let what: String
    let advice: String
}

struct Incident: Codable, Identifiable, Hashable {
    enum Kind: String, Codable {
        case hot, warm, heavyLoad, runaway, memory, disk, stall

        var icon: String {
            switch self {
            case .hot: "thermometer.sun.fill"
            case .warm: "thermometer.medium"
            case .heavyLoad: "cpu"
            case .runaway: "flame"
            case .memory: "memorychip"
            case .disk: "externaldrive.badge.exclamationmark"
            case .stall: "hourglass"
            }
        }
        var severity: Int {
            switch self {
            case .hot, .stall: 3
            case .runaway, .memory: 2
            default: 1
            }
        }
    }

    var id = UUID()
    let date: Date
    let kind: Kind
    let title: String
    let summary: String
    let culprits: [Culprit]
    let context: [String]
}

/// Persists incidents to Application Support (small JSON, capped).
enum IncidentStore {
    private static var url: URL { Prefs.supportDirectory.appendingPathComponent("incidents.json") }

    static func load() -> [Incident] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return (try? dec.decode([Incident].self, from: data)) ?? []
    }

    static func save(_ incidents: [Incident]) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        if let data = try? enc.encode(Array(incidents.prefix(300))) { try? data.write(to: url, options: .atomic) }
    }
}
