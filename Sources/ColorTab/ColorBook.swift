import Foundation
import SwitcherCore

/// 설정 파일과 색 결정을 묶는다. 처음 보는 앱은 자동 색을 배정해 바로 저장하고,
/// 파일을 직접 고치면 다시 읽어 들인다.
@MainActor
final class ColorBook: ObservableObject {
    @Published private(set) var config: Config
    let store: ConfigStore
    private var watcher: DispatchSourceFileSystemObject?

    init(store: ConfigStore) {
        self.store = store
        self.config = store.load()
    }

    /// 칸들의 색. 색이 없는 앱은 자동 배정하고 한 번에 저장한다.
    func colors(for windows: [WindowInfo]) -> [HexColor] {
        var c = config
        for w in windows { c = AutoColorAssigner.ensuringColor(for: w.bundleID, in: c) }
        c = AutoColorAssigner.ensuringWindowColors(for: windows, in: c)
        if c != config { update { $0 = c } }
        return windows.map { ColorResolver.color(for: $0, in: c) ?? Palette.entries[0].color }
    }

    func color(for window: WindowInfo) -> HexColor {
        colors(for: [window])[0]
    }

    func pruneWindowColors(keeping live: Set<UInt32>) {
        guard !live.isEmpty, config.windowColors.contains(where: { !live.contains($0.windowNumber) }) else { return }
        update { $0.pruneWindowColors(keeping: live) }
    }

    func update(_ mutate: (inout Config) -> Void) {
        var c = config
        mutate(&c)
        config = c
        do { try store.save(c) } catch { NSLog("ColorTab: 설정 저장 실패 \(error)") }
    }

    /// 설정 폴더를 감시해 파일이 바뀌면 다시 읽는다(직접 편집 지원)
    func startWatching() {
        let dir = store.url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fd = open(dir.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.reloadIfChanged() }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        watcher = source
    }

    private func reloadIfChanged() {
        guard let loaded = store.loadIfValid(), loaded != config else { return }
        config = loaded
    }
}
