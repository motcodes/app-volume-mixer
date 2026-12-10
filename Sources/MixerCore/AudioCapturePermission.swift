import Foundation

/// Audio-capture TCC status via the private TCC SPI (same approach as insidegui/AudioCap).
public enum AudioCapturePermission {
    public enum Status: Equatable, Sendable { case unknown, denied, authorized }

    private typealias PreflightFn = @convention(c) (CFString, CFDictionary?) -> Int
    private typealias RequestFn = @convention(c) (CFString, CFDictionary?, @escaping (Bool) -> Void) -> Void

    private static let service = "kTCCServiceAudioCapture" as CFString

    private static let handle: UnsafeMutableRawPointer? =
        dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_NOW)

    private static let preflightFn: PreflightFn? = {
        guard let handle, let sym = dlsym(handle, "TCCAccessPreflight") else { return nil }
        return unsafeBitCast(sym, to: PreflightFn.self)
    }()

    private static let requestFn: RequestFn? = {
        guard let handle, let sym = dlsym(handle, "TCCAccessRequest") else { return nil }
        return unsafeBitCast(sym, to: RequestFn.self)
    }()

    /// Falls back to `.authorized` when the SPI is unavailable; the OS then prompts on first start.
    public static func preflight() -> Status {
        guard let preflightFn else { return .authorized }
        switch preflightFn(service, nil) {
        case 0: return .authorized
        case 1: return .denied
        default: return .unknown
        }
    }

    public static func request(_ done: @escaping (Bool) -> Void) {
        guard let requestFn else { done(true); return }
        requestFn(service, nil, done)
    }
}
