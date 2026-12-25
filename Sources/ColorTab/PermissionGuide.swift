import AppKit
import SwiftUI

@MainActor
final class PermissionGuide {
    private var window: NSWindow?

    static func openSystemSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 420, height: 220),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "ColorTab"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: PermissionGuideView())
            w.center()
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func close() {
        window?.close()
    }
}

struct PermissionGuideView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("손쉬운 사용 권한이 필요해요")
                .font(.system(size: 17, weight: .semibold))
            Text("⌘Tab을 받고 창을 옮기려면 시스템 설정 → 개인정보 보호 및 보안 → 손쉬운 사용에서 ColorTab을 켜 주세요. 켜면 다시 실행하지 않아도 바로 동작해요.")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("시스템 설정 열기") { PermissionGuide.openSystemSettings() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 420)
    }
}
