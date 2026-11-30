import Foundation
import MachO
import Security

@objc public protocol PowerSamplingService {
    func sample(withReply reply: @escaping (Data?, String?) -> Void)
}

public enum PowerServiceIdentity {
    public static let name = "local.iports.power-helper"
    public static let plistName = "local.iports.power-helper.plist"

    /// launchd may supply a relative argv[0]. dyld knows the actual loaded path.
    public static func executableURL() throws -> URL {
        var size: UInt32 = 0
        _ = _NSGetExecutablePath(nil, &size)
        var buffer = [CChar](repeating: 0, count: Int(size))
        guard _NSGetExecutablePath(&buffer, &size) == 0 else {
            throw CocoaError(.fileReadUnknown)
        }
        let path = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        return URL(fileURLWithPath: path).resolvingSymlinksInPath()
    }

    /// Pin each connection to the signed executable in the same installation,
    /// including the exact code hash for ad-hoc builds. A bundle ID alone is insufficient.
    public static func requirement(for executable: URL) throws -> String {
        var code: SecStaticCode?
        var requirement: SecRequirement?
        var text: CFString?
        guard SecStaticCodeCreateWithPath(executable as CFURL, [], &code) == errSecSuccess,
            let code,
            SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate), nil)
                == errSecSuccess,
            SecCodeCopyDesignatedRequirement(code, [], &requirement) == errSecSuccess,
            let requirement, SecRequirementCopyString(requirement, [], &text) == errSecSuccess,
            let text
        else { throw CocoaError(.executableNotLoadable) }
        return text as String
    }
}
