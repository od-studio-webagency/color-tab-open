/// 처음 보는 앱에 지금 가장 적게 쓰인 팔레트 색을 배정한다. 동률이면 팔레트 순서.
public enum AutoColorAssigner {
    public static func nextColor(in config: Config) -> HexColor {
        var counts: [HexColor: Int] = [:]
        for app in config.apps.values { counts[app.color, default: 0] += 1 }
        for rule in config.windowRules { counts[rule.color, default: 0] += 1 }
        for w in config.windowColors { counts[w.color, default: 0] += 1 }
        let palette = Palette.entries.map(\.color)
        let fewest = palette.map { counts[$0] ?? 0 }.min() ?? 0
        return palette.first { (counts[$0] ?? 0) == fewest }!
    }

    /// 이 앱에 색이 없으면 자동 색을 넣은 새 설정을 돌려준다. 있으면 그대로.
    public static func ensuringColor(for bundleID: String, in config: Config) -> Config {
        guard config.apps[bundleID] == nil else { return config }
        var c = config
        c.apps[bundleID] = AppColor(color: nextColor(in: config), auto: true)
        return c
    }
}
