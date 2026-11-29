import Foundation
import HoldlineCore

/// One JSON save file in Application Support, mirrored to iCloud key-value
/// storage. On a conflict the save with more lifetime Scrap wins; saves are
/// never merged.
@MainActor
final class Persistence {
    private let fileURL: URL
    private let remoteBalanceURL: URL
    private let cloud = NSUbiquitousKeyValueStore.default
    private let cloudKey = "save.v1"
    private var observer: NSObjectProtocol?
    private let enabled: Bool

    /// Called when another device pushed a save through iCloud.
    var onCloudChange: ((SaveData) -> Void)?

    init(enabled: Bool = true) {
        self.enabled = enabled
        let folder = (try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )) ?? FileManager.default.temporaryDirectory
        fileURL = folder.appendingPathComponent("save.json")
        remoteBalanceURL = folder.appendingPathComponent("balance-remote.json")
        guard enabled else { return }
        observer = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: cloud,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, let save = self.loadCloud() else { return }
                self.onCloudChange?(save)
            }
        }
        cloud.synchronize()
    }

    var isCloudAvailable: Bool { FileManager.default.ubiquityIdentityToken != nil }

    func loadLocal() -> SaveData? {
        guard enabled, let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? SaveCoding.decode(data)
    }

    func loadCloud() -> SaveData? {
        guard enabled, let data = cloud.data(forKey: cloudKey) else { return nil }
        return try? SaveCoding.decode(data)
    }

    /// The best available save, applying the conflict rule.
    func load() -> SaveData? {
        SaveCoding.resolve(local: loadLocal(), remote: loadCloud())
    }

    func save(_ save: SaveData) {
        guard enabled, let data = try? SaveCoding.encode(save) else { return }
        try? data.write(to: fileURL, options: [.atomic])
        // Key-value storage allows 1 MB per key; the save is a few KB.
        if data.count < 900_000 {
            cloud.set(data, forKey: cloudKey)
        }
    }

    func cachedRemoteBalance() -> Data? {
        guard enabled else { return nil }
        return try? Data(contentsOf: remoteBalanceURL)
    }

    func storeRemoteBalance(_ data: Data) {
        guard enabled else { return }
        try? data.write(to: remoteBalanceURL, options: [.atomic])
    }
}

/// Fetches the optional remote balance file. It is a static, versioned JSON
/// file with no secrets; the game ignores it if it's invalid or unreachable.
enum RemoteBalance {
    static var url: URL? {
        (Bundle.main.object(forInfoDictionaryKey: "HLRemoteBalanceURL") as? String).flatMap(URL.init(string:))
    }

    static func fetch() async -> Data? {
        guard let url else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              (try? BalanceLoader.decode(data)) != nil else { return nil }
        return data
    }
}
