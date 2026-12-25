import Foundation

/// 설정 파일 읽기·쓰기. 파일이 통째로 깨져 있으면 `config.broken.json`으로 옮기고 빈 설정으로 시작한다.
public final class ConfigStore: @unchecked Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public static var defaultURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ColorTab/config.json")
    }

    public func load() -> Config {
        guard let data = try? Data(contentsOf: url) else { return .empty }
        if let config = try? JSONDecoder().decode(Config.self, from: data) { return config }
        let backup = url.deletingLastPathComponent().appendingPathComponent("config.broken.json")
        try? FileManager.default.removeItem(at: backup)
        try? FileManager.default.moveItem(at: url, to: backup)
        return .empty
    }

    /// 파일을 직접 고치는 중일 때 쓰는 읽기: 없거나 깨져 있으면 nil(파일은 건드리지 않음)
    public func loadIfValid() -> Config? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Config.self, from: data)
    }

    public func save(_ config: Config) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(config).write(to: url, options: .atomic)
    }
}
