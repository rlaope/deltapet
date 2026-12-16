import Foundation

enum Updates {
    static let site = URL(string: "https://rlaope.github.io/deltapet/")!
    enum Result: Equatable {
        case checking, current, newer(String), unavailable
        var label: String {
            switch self {
            case .checking: return "Checking…"
            case .current: return "Up to date"
            case .newer(let version): return "Get v\(version) ↗"
            case .unavailable: return "Check failed. Retry?"
            }
        }
    }

    static func compare(_ text: String, installed: String) -> Result {
        func parts(_ version: String) -> [Int]? {
            let fields = version.split(separator: ".", omittingEmptySubsequences: false)
            guard fields.count == 3, fields.allSatisfy({
                (1...5).contains($0.count) && $0.utf8.allSatisfy { (48...57).contains($0) }
            }) else { return nil }
            return fields.compactMap { Int($0) }
        }
        let version = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let latest = parts(version), let local = parts(installed) else { return .unavailable }
        return local.lexicographicallyPrecedes(latest) ? .newer(version) : .current
    }

    static func check(_ completion: @escaping (Result) -> Void) -> URLSessionDataTask {
        let installed = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let request = URLRequest(url: site.appendingPathComponent("version.txt"),
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            if (error as? URLError)?.code == .cancelled { return }
            let result: Result
            if error == nil, (response as? HTTPURLResponse)?.statusCode == 200,
               let data, data.count <= 64, let text = String(data: data, encoding: .utf8) {
                result = compare(text, installed: installed)
            } else {
                result = .unavailable
            }
            DispatchQueue.main.async { completion(result) }
        }
        task.resume()
        return task
    }
}
