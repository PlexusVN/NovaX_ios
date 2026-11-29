import Foundation

/// Production public configuration. Private signing/master keys stay on the server.
enum AppSecurityConfiguration {
    // Owner-selected network-only client policy. ESign/KSign installs need no
    // release seal, App Store receipt, Team ID, debugger or jailbreak checks.
    // Server key/session/proof authorization and encrypted delivery stay on.
    static let localIntegrityEnforced = false
    static let apiOrigin = "https://zynox.click"
    static let apiHost = "zynox.click"
    static let tlsLeafPin = "7NfgIVpP+fdJQCMiloG7ljIWxP5OZEiAGfsc6+jgcQA="
    // Leaf plus the currently deployed WE1 intermediate: ordinary leaf renewal
    // remains possible, without trusting an arbitrary user-installed proxy CA.
    // Verified against the live, normally validated TLS chain on 2026-11-07.
    static let tlsCertificatePins: Set<String> = [
        tlsLeafPin,
        "IdQUF8E+9XNz3x4jmjWBYdYAZvahNfxagxuz9wc77wA=",
        "HfwWBfutNY2LyET3bRUgP6ycpcGnn9SFf/ryhk++v5Y="
    ]
    static func permitsCertificatePins(_ pins: [String]) -> Bool {
        !tlsCertificatePins.isDisjoint(with: pins)
    }
    static let signingKeyId = "astra-rsa-2026-11-29"
    static let signingPublicKeyPKCS1Base64 = "MIIBigKCAYEAt1Lr5rRyvTGFXBVlMkBzzUuYktLvd7i1ull4nooUnce5uVAyRRVofmW+lhuzpEhau6ajLrHUVBLn1TNOT5MsA2iR1Q8J3XADRSVIFuh6KDWuKsDyouoSjG1w66z1XjBpjFZKl39+37kMPAS0HmcD8m5+kEwfdxgpsS6kMRbtPT7Y9KkWWikePEuvXpkzk5omgMrO/bADgi+D9lbJ7Z1iUid+eQO+yLXHlbIL1l1mQicS//TulYKrBgroqPmUGbbKp4MKLYljzHR2ojZJrlK0LercswLQkYdTc068obsM0/rJKGSdHwg7oMwd/WLlGHi6/yfPA7AVZ0VF9/hDuc6omxTpbeNsstbWIal/c7r5NIJehXmUzhs3B1KCTlDSTWvN3D9vVVrBVJwGt0lLrs+OWH0A0Yr//BslQl8SGFnxoGov+pHr2/G/qA4TK9SVscLy5NA/7DaiS4I6TPKxKsgbiz/HPYLFp529aHHI8nfOTnDhJ39b8uL4JXZy4UQz/g6PAgMBAAE="
    static let productSecret = "NovaX-auth-key"
    static var isConfigured: Bool { true }
    /// Legacy aliases remain available for compatibility; preparation loads its
    /// actual targets from the current authenticated catalog.
    static var protectedBundleIDs: [String] {
        ["ffth", "ffmax", "capcut"].compactMap { protectedBundleID(forVariant: $0) }.sorted()
    }
    static func protectedBundleID(forVariant variant: String) -> String? {
        switch variant {
        case "ffth": return "com.dts.freefireth"
        case "ffmax": return "com.dts.freefiremax"
        case "capcut": return "com.lemon.lvoverseas"
        default:
            let prefix = "bundle:"
            guard variant.hasPrefix(prefix) else { return nil }
            let bundleID = String(variant.dropFirst(prefix.count))
            return isValidProtectedBundleID(bundleID) ? bundleID : nil
        }
    }

    /// Matches the server package-target grammar without normalizing identity.
    /// Every component is ASCII alphanumeric with optional interior hyphens.
    static func isValidProtectedBundleID(_ bundleID: String) -> Bool {
        let bytes = Array(bundleID.utf8)
        guard !bytes.isEmpty, bytes.count <= 255 else { return false }
        var componentLength = 0
        var lastWasHyphen = false
        var dots = 0
        for byte in bytes {
            switch byte {
            case 48...57, 65...90, 97...122:
                componentLength += 1
                lastWasHyphen = false
            case 45:
                guard componentLength > 0 else { return false }
                componentLength += 1
                lastWasHyphen = true
            case 46:
                guard componentLength > 0, !lastWasHyphen else { return false }
                dots += 1
                componentLength = 0
                lastWasHyphen = false
            default:
                return false
            }
        }
        return dots >= 1 && componentLength > 0 && !lastWasHyphen
    }

    /// Arbitrary application targets apply only to packages. Native payloads
    /// keep their existing game-specific destination and restore contracts.
    static func permitsProtectedArtifact(variant: String, kind: String) -> Bool {
        switch kind {
        case "package": return protectedBundleID(forVariant: variant) != nil
        case "mod", "original": return variant == "ffth" || variant == "ffmax"
        default: return false
        }
    }

    /// The authenticated artifact target must bind every declared package target.
    /// A valid identifier alone never authorizes a package for another app.
    static func permitsProtectedPackage(variant: String, bundleIDs: [String]) -> Bool {
        guard let expected = protectedBundleID(forVariant: variant), !bundleIDs.isEmpty else { return false }
        return bundleIDs.allSatisfy { $0 == expected }
    }
}
