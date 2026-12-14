import Foundation

@main struct CertificatePinSelfCheck {
    static func main() {
        precondition(AppSecurityConfiguration.permitsCertificatePins([AppSecurityConfiguration.tlsLeafPin]))
        precondition(AppSecurityConfiguration.permitsCertificatePins([
            "new-leaf", "oof/q3Ysxpom1IIDft9wH2U86JkCXGKn5cuIu5tBnLs="]))
        precondition(!AppSecurityConfiguration.permitsCertificatePins([]))
        precondition(!AppSecurityConfiguration.permitsCertificatePins(["proxy-leaf", "user-installed-root"]))
        precondition(!AppSecurityConfiguration.permitsCertificatePins([
            "69QQQOS7PsdCyeOB0x7ypBpItmhclufO88HfbNQzHJk="]))
        print("[PASS] current leaf/WE1 renewal accepted; unknown/user/root-only chain denied")
    }
}
