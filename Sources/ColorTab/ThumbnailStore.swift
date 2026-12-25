import AppKit
import ScreenCaptureKit

/// 창 미리보기. ScreenCaptureKit으로 창 번호별 이미지를 찍어 캐시한다(화면 기록 권한 필요).
/// ⌘Tab을 누를 때마다 다시 찍고, 그 사이에는 마지막 이미지를 보여 준다.
@MainActor
final class ThumbnailStore {
    private(set) var images: [UInt32: NSImage] = [:]
    private var generation = 0

    var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    /// 권한 목록에 ColorTab을 올리고 시스템 요청을 띄운다(macOS가 한 번만 띄움)
    static func requestPermission() {
        _ = CGRequestScreenCaptureAccess()
    }

    static func openSystemSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }

    /// 창들을 새로 찍는다. 한 장씩 도착할 때마다 `onImage`를 부른다. 최소화된 창은 찍지 않는다(캐시 유지).
    func refresh(_ numbers: [UInt32], pixelWidth: CGFloat, onImage: @escaping @MainActor (UInt32, NSImage) -> Void) {
        guard hasPermission, !numbers.isEmpty else { return }
        generation += 1
        let gen = generation
        Task { @MainActor in
            guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) else { return }
            let byNumber = Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { a, _ in a })
            for number in numbers {
                guard gen == generation, let window = byNumber[number], window.frame.width > 1 else { continue }
                Task { @MainActor in
                    guard let image = await Self.capture(window, pixelWidth: pixelWidth) else { return }
                    self.images[number] = image
                    onImage(number, image)
                }
            }
        }
    }

    /// 닫힌 창의 이미지를 버린다
    func prune(keeping live: Set<UInt32>) {
        images = images.filter { live.contains($0.key) }
    }

    private static func capture(_ window: SCWindow, pixelWidth: CGFloat) async -> NSImage? {
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCStreamConfiguration()
        let scale = min(1, pixelWidth / window.frame.width)
        config.width = max(1, Int(window.frame.width * scale))
        config.height = max(1, Int(window.frame.height * scale))
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        guard let cg = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }
}
