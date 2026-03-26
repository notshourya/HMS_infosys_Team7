//
//  MedicationCatalogService.swift
//  HMS_Team7
//
//  Fetches medications catalog from Supabase and provides local search.
//

import Foundation

struct CatalogMedication: Identifiable, Decodable {
    let id: UUID
    let name: String
    let genericName: String?
    let category: String?
    let commonDosages: [String]?
    let frequencyOptions: [String]?
    let price: Decimal?

    enum CodingKeys: String, CodingKey {
        case id, name
        case genericName      = "generic_name"
        case category
        case commonDosages    = "common_dosages"
        case frequencyOptions = "frequency_options"
        case price
    }
}

actor MedicationCatalogService {
    static let shared = MedicationCatalogService()
    private init() {}

    private var cache: [CatalogMedication] = []
    private var isFetched = false

    /// Returns cached catalog, fetching once if needed.
    func catalog(accessToken: String) async -> [CatalogMedication] {
        if isFetched { return cache }
        guard let base = SupabaseConfig.url else { return [] }
        let url = base
            .appendingPathComponent("rest/v1/medications_catalog")
            .appending(queryItems: [
                URLQueryItem(name: "select", value: "id,name,generic_name,category,common_dosages,frequency_options,price"),
                URLQueryItem(name: "is_active", value: "eq.true"),
                URLQueryItem(name: "order", value: "name.asc"),
            ])

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return []
        }

        let decoder = JSONDecoder()
        if let meds = try? decoder.decode([CatalogMedication].self, from: data) {
            cache = meds
            isFetched = true
        }
        return cache
    }

    /// Synchronous search on the cached list — call after catalog() has been awaited.
    func search(_ query: String) -> [CatalogMedication] {
        guard !query.isEmpty else { return [] }
        let lower = query.lowercased()
        return cache
            .filter { $0.name.lowercased().contains(lower) || ($0.genericName?.lowercased().contains(lower) ?? false) }
            .prefix(8)
            .map { $0 }
    }
}

private extension URL {
    nonisolated func appending(queryItems: [URLQueryItem]) -> URL {
        guard var comps = URLComponents(url: self, resolvingAgainstBaseURL: false) else { return self }
        comps.queryItems = (comps.queryItems ?? []) + queryItems
        return comps.url ?? self
    }
}
