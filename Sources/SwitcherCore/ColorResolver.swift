/// 창 하나의 테두리 색: 창 직접 지정 > 창 제목 규칙 > 앱 색. 모두 없으면 nil(호출 측이 자동 배정).
public enum ColorResolver {
    public static func color(for window: WindowInfo, in config: Config) -> HexColor? {
        if let c = config.windowColor(bundleID: window.bundleID, windowNumber: window.windowNumber) { return c }
        if !window.title.isEmpty {
            let rule = config.windowRules.first {
                $0.bundleID == window.bundleID && !$0.titleContains.isEmpty
                    && window.title.localizedCaseInsensitiveContains($0.titleContains)
            }
            if let rule { return rule.color }
        }
        return config.apps[window.bundleID]?.color
    }
}
