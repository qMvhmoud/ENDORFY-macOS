import EndorfyCore
import Foundation

/// Local configurations per device, the equivalent of the configurator's IndexedDB store.
struct DeviceProfiles: Codable {
    var id: String
    var deviceName: String
    var deviceType: Int
    var profiles: [DeviceProfile]
    var activeFileID: Int?
}

@MainActor
final class ProfileStore {
    static let maxCustomConfigs = 10
    private let fileURL: URL
    private(set) var data: DeviceProfiles

    init(model: DeviceModel, deviceType: Int, inMemory: Bool = false) {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ENDORFY", isDirectory: true).appendingPathComponent("devices", isDirectory: true)
        fileURL = dir.appendingPathComponent("\(model.configID).json")
        if !inMemory, let d = try? Data(contentsOf: fileURL), let decoded = try? JSONDecoder().decode(DeviceProfiles.self, from: d) {
            data = decoded
        } else {
            data = DeviceProfiles(id: model.configID, deviceName: model.name, deviceType: deviceType, profiles: [], activeFileID: 0)
        }
        self.inMemory = inMemory
    }

    private let inMemory: Bool

    var profiles: [DeviceProfile] { data.profiles }
    var activeFileID: Int { data.activeFileID ?? 0 }
    var customProfiles: [DeviceProfile] { data.profiles.filter { $0.fileID != 0 } }

    func profile(_ fileID: Int) -> DeviceProfile? { data.profiles.first { $0.fileID == fileID } }

    func save() {
        guard !inMemory else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            try enc.encode(data).write(to: fileURL, options: .atomic)
        } catch {
            NSLog("ENDORFY: cannot save profiles: \(error)")
        }
    }

    func upsert(_ p: DeviceProfile) {
        if let i = data.profiles.firstIndex(where: { $0.fileID == p.fileID }) { data.profiles[i] = p } else if p.fileID == 0 { data.profiles.insert(p, at: 0) } else { data.profiles.append(p) }
        save()
    }

    func setActive(_ fileID: Int) {
        data.activeFileID = fileID
        for i in data.profiles.indices { data.profiles[i].createConfigFile = data.profiles[i].fileID == fileID }
        save()
    }

    func rename(_ fileID: Int, to name: String) {
        guard let i = data.profiles.firstIndex(where: { $0.fileID == fileID }) else { return }
        data.profiles[i].name = name
        save()
    }

    func delete(_ ids: [Int]) {
        data.profiles.removeAll { ids.contains($0.fileID) && $0.fileID != 0 }
        if !data.profiles.contains(where: { $0.fileID == activeFileID }) { data.activeFileID = 0 }
        save()
    }

    func newFileID() -> Int { Int(Date().timeIntervalSince1970 * 1000) }
}
