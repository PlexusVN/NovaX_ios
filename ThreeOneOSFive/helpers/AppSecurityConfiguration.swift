import Foundation

/// Production public configuration. Private signing/master keys stay on the server.
enum AppSecurityConfiguration {
    // Server authorization retains auth/data mode (no IPA seal or auto bans).
    // Independent local gates protect every API request and patch commit.
    static let authAndDataProtectionOnly = true
    static let localIntegrityEnforced = false
    static let networkProtectionEnforced = true
    static let deviceEnvironmentEnforced = true
    static let apiOrigin = "https://zynox.click"
    static let apiHost = "zynox.click"
    static let tlsLeafPin = "7NfgIVpP+fdJQCMiloG7ljIWxP5OZEiAGfsc6+jgcQA="
    // Exact leaf and WE1 intermediate DER digests, verified with normal TLS
    // hostname/CA validation on 2026-12-03. Never include a general root CA.
    // ATS additionally pins WE1's SPKI in Info.plist; plan rotations before
    // replacing WE1 or release an updated app to recover from a pin mismatch.
    static let tlsCertificatePins: Set<String> = [
        tlsLeafPin,
        "oof/q3Ysxpom1IIDft9wH2U86JkCXGKn5cuIu5tBnLs=",
        // Same WE1 public key, GTS Root R4 cross-sign served by Cloudflare.
        "HfwWBfutNY2LyET3bRUgP6ycpcGnn9SFf/ryhk++v5Y="
    ]
    static func permitsCertificatePins(_ pins: [String]) -> Bool {
        !tlsCertificatePins.isDisjoint(with: pins)
    }
    static let signingKeyId = "novax-rsa-2026-11-29"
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
        case "ffvn": return "com.dts.freefirevn"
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
