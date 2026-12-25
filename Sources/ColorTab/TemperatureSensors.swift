import Darwin
import Foundation

/// 가장 뜨거운 온도 센서 값(°C). Apple Silicon 온도는 공개 API가 없어 IOKit의 비공개 HID 센서 함수로 읽는다
/// (RunCat·Stats와 같은 방식, 읽기만 한다). 함수를 못 찾거나 실패하면 nil → 화면은 "열 정상" 같은 상태로 대신한다.
/// HID 클라이언트는 만든 스레드에서만 써야 해서, 생성과 읽기를 모두 MeasureThread에서 한다.
final class TemperatureSensors: @unchecked Sendable {
    private typealias CreateClient = @convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?
    private typealias SetMatching = @convention(c) (CFTypeRef, CFDictionary) -> Int32
    private typealias CopyServices = @convention(c) (CFTypeRef) -> Unmanaged<CFArray>?
    private typealias CopyEvent = @convention(c) (CFTypeRef, Int64, Int32, Int64) -> Unmanaged<CFTypeRef>?
    private typealias GetFloat = @convention(c) (CFTypeRef, Int32) -> Double
    private typealias CopyProperty = @convention(c) (CFTypeRef, CFString) -> Unmanaged<CFTypeRef>?

    private static let temperatureEvent: Int64 = 15          // kIOHIDEventTypeTemperature
    private static let temperatureField: Int32 = 15 << 16    // IOHIDEventFieldBase(kIOHIDEventTypeTemperature)

    private let copyEvent: CopyEvent?
    private let getFloat: GetFloat?
    private var services: [CFTypeRef] = []
    /// 센서 목록이 살아 있게 클라이언트도 붙잡아 둔다
    private var client: CFTypeRef?

    init() {
        let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW)
        func symbol<T>(_ name: String, _: T.Type) -> T? {
            guard let handle, let p = dlsym(handle, name) else { return nil }
            return unsafeBitCast(p, to: T.self)
        }
        copyEvent = symbol("IOHIDServiceClientCopyEvent", CopyEvent.self)
        getFloat = symbol("IOHIDEventGetFloatValue", GetFloat.self)
        guard let create = symbol("IOHIDEventSystemClientCreate", CreateClient.self),
              let setMatching = symbol("IOHIDEventSystemClientSetMatching", SetMatching.self),
              let copyServices = symbol("IOHIDEventSystemClientCopyServices", CopyServices.self),
              let clientRef = create(kCFAllocatorDefault)?.takeRetainedValue() else { return }
        // Apple 벤더 페이지(0xff00)의 온도 센서(usage 5)
        let matching = ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary
        _ = setMatching(clientRef, matching)
        guard let list = copyServices(clientRef)?.takeRetainedValue() as? [CFTypeRef] else { return }
        // 최고 온도는 칩(PMU) 센서에서 나온다. 그것만 읽어 시간을 줄이고, 없으면 전부.
        if let copyProperty = symbol("IOHIDServiceClientCopyProperty", CopyProperty.self) {
            let pmu = list.filter { (copyProperty($0, "Product" as CFString)?.takeRetainedValue() as? String)?.hasPrefix("PMU") == true }
            services = pmu.isEmpty ? list : pmu
        } else {
            services = list
        }
        self.client = clientRef
    }

    /// 모든 센서 중 최고 온도. 말이 안 되는 값(0 이하, 150 이상)은 뺀다.
    func hottest() -> Double? {
        guard let copyEvent, let getFloat, !services.isEmpty else { return nil }
        var best: Double?
        for service in services {
            guard let event = copyEvent(service, Self.temperatureEvent, 0, 0)?.takeRetainedValue() else { continue }
            let value = getFloat(event, Self.temperatureField)
            if value > 0, value < 150 { best = max(best ?? 0, value) }
        }
        return best
    }
}

/// 측정 전용 스레드 하나. 맡긴 일을 항상 같은 스레드에서 차례로 실행한다(HID 센서 클라이언트가 스레드를 가린다).
final class MeasureThread: Thread, @unchecked Sendable {
    static let shared: MeasureThread = {
        let t = MeasureThread()
        t.name = "colortab.measure"
        t.qualityOfService = .userInitiated
        t.start()
        return t
    }()

    private let signal = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var jobs: [() -> Void] = []

    func run(_ job: @escaping () -> Void) {
        lock.lock(); jobs.append(job); lock.unlock()
        signal.signal()
    }

    override func main() {
        while true {
            signal.wait()
            lock.lock()
            let job = jobs.isEmpty ? nil : jobs.removeFirst()
            lock.unlock()
            autoreleasepool { job?() }
        }
    }
}
