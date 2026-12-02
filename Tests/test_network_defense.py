"""Exercise the actual proxy parser and Apple SecTrust pin boundary."""
from pathlib import Path
import hashlib
import plistlib
import platform
import shutil
import subprocess
import tempfile
import unittest
from test_arbitrary_package_targets import swift_commands

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / 'ThreeOneOSFive/views/SecurityUtils.swift'


class NetworkDefenseTests(unittest.TestCase):
    def test_ats_pinning_is_limited_to_api_host_and_disallows_arbitrary_loads(self):
        info = plistlib.loads((ROOT / 'ThreeOneOSFive/Info.plist').read_bytes())
        ats = info['NSAppTransportSecurity']
        self.assertFalse(ats.get('NSAllowsArbitraryLoads', False))
        pinned = ats['NSPinnedDomains']
        self.assertEqual(set(pinned), {'zynox.click'})
        self.assertEqual(pinned['zynox.click']['NSPinnedCAIdentities'], [
            {'SPKI-SHA256-BASE64': 'kIdp6NNEd8wsugYyyIYFsi1ylMCED3hZbSR8ZFsa/A4='}])

    def test_actual_proxy_parser_rejects_global_and_scoped_proxies_but_allows_plain_vpn(self):
        compiler, translate, execute = swift_commands(self)
        parser = SOURCE.read_text(encoding='utf-8').split('enum SystemProxyPolicy {')[1].split('// Legacy API')[0]
        code = 'import Foundation\nenum SystemProxyPolicy {' + parser + r'''
func require(_ condition: Bool) { precondition(condition) }
require(!SystemProxyPolicy.hasExplicitProxy([:]))
for key in ["HTTPEnable", "HTTPSEnable", "SOCKSEnable", "ProxyAutoConfigEnable", "ProxyAutoDiscoveryEnable"] {
    require(SystemProxyPolicy.hasExplicitProxy([key: NSNumber(value: 1)]))
    require(SystemProxyPolicy.hasExplicitProxy([key: true]))
    require(!SystemProxyPolicy.hasExplicitProxy([key: false]))
    require(!SystemProxyPolicy.hasExplicitProxy([key: NSNumber(value: 0)]))
    require(SystemProxyPolicy.hasExplicitProxy(["__SCOPED__": ["en0": [key: 1]]]))
    require(SystemProxyPolicy.hasExplicitProxy(["__SCOPED__": ["utun5": [key: 1]]]))
}
require(!SystemProxyPolicy.hasExplicitProxy(["__SCOPED__": ["utun5": ["ExceptionsList": ["10.7.0.1"]]]]))
require(!SystemProxyPolicy.hasExplicitProxy(["__SCOPED__": ["utun5": ["HTTPEnable": 0, "HTTPSEnable": 0]]]))
print("[PASS] actual proxy parser: HTTP/HTTPS/SOCKS/PAC global + scoped; route-only VPN allowed")
'''
        with tempfile.TemporaryDirectory() as directory:
            script = Path(directory) / 'ProxyParser.swift'
            binary = Path(directory) / 'proxy-parser'
            script.write_text(code, encoding='utf-8')
            subprocess.run(compiler + [translate(script), '-o', translate(binary)], check=True, timeout=60)
            subprocess.run(execute(binary), check=True, timeout=30)

    @unittest.skipUnless(platform.system() == 'Darwin' and shutil.which('openssl'), 'requires Apple SecTrust and openssl')
    def test_real_apple_trust_requires_valid_hostname_chain_and_matching_pin(self):
        trust = SOURCE.read_text(encoding='utf-8').split('enum AstraServerTrust {')[1].split('final class CertPinningDelegate')[0]
        # The production trust body executes unchanged. Only the pin configuration
        # is supplied by an isolated, explicitly trusted test certificate.
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            (folder / 'ca.cnf').write_text('[req]\ndistinguished_name=dn\nx509_extensions=ca\nprompt=no\n'
                '[dn]\nCN=Astra isolated test CA\n[ca]\nbasicConstraints=critical,CA:TRUE\n'
                'keyUsage=critical,keyCertSign,cRLSign\n', encoding='utf-8')
            (folder / 'leaf.cnf').write_text('basicConstraints=critical,CA:FALSE\n'
                'keyUsage=critical,digitalSignature,keyEncipherment\nextendedKeyUsage=serverAuth\n'
                'subjectAltName=DNS:zynox.click\n', encoding='utf-8')
            commands = [
                ['req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-keyout', str(folder / 'ca.key'),
                 '-out', str(folder / 'ca.pem'), '-days', '1', '-config', str(folder / 'ca.cnf')],
                ['req', '-new', '-newkey', 'rsa:2048', '-nodes', '-keyout', str(folder / 'leaf.key'),
                 '-out', str(folder / 'leaf.csr'), '-subj', '/CN=zynox.click'],
                ['x509', '-req', '-in', str(folder / 'leaf.csr'), '-CA', str(folder / 'ca.pem'),
                 '-CAkey', str(folder / 'ca.key'), '-CAcreateserial', '-out', str(folder / 'cert.pem'),
                 '-days', '1', '-sha256', '-extfile', str(folder / 'leaf.cnf')],
            ]
            for command in commands:
                subprocess.run(['openssl'] + command, check=True, capture_output=True, timeout=30)
            (folder / 'wrong-host.cnf').write_text((folder / 'leaf.cnf').read_text().replace(
                'DNS:zynox.click', 'DNS:other.invalid'), encoding='utf-8')
            subprocess.run(['openssl', 'x509', '-req', '-in', str(folder / 'leaf.csr'),
                '-CA', str(folder / 'ca.pem'), '-CAkey', str(folder / 'ca.key'),
                '-set_serial', '2', '-out', str(folder / 'wrong-host.pem'), '-days', '1',
                '-sha256', '-extfile', str(folder / 'wrong-host.cnf')], check=True, capture_output=True, timeout=30)
            for name in ['ca', 'cert', 'wrong-host']:
                subprocess.run(['openssl', 'x509', '-in', str(folder / (name + '.pem')), '-outform', 'der',
                    '-out', str(folder / (name + '.der'))], check=True, capture_output=True, timeout=30)
            import base64
            pin = base64.b64encode(hashlib.sha256((folder / 'cert.der').read_bytes()).digest()).decode()
            code = '''import Foundation
import Security
import CryptoKit
enum AppSecurityConfiguration {
    static var tlsCertificatePins: Set<String> { [CommandLine.arguments[3]] }
}
enum AstraServerTrust {''' + trust + r'''
let bytes = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
let cert = SecCertificateCreateWithData(nil, bytes as CFData)!
let caBytes = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2]))
let ca = SecCertificateCreateWithData(nil, caBytes as CFData)!
func makeTrust(anchored: Bool) -> SecTrust {
    var value: SecTrust?
    precondition(SecTrustCreateWithCertificates([cert, ca] as CFArray, SecPolicyCreateSSL(true, "zynox.click" as CFString), &value) == errSecSuccess)
    if anchored {
        precondition(SecTrustSetAnchorCertificates(value!, [ca] as CFArray) == errSecSuccess)
        precondition(SecTrustSetAnchorCertificatesOnly(value!, true) == errSecSuccess)
    }
    return value!
}
precondition(!AstraServerTrust.accepts(makeTrust(anchored: false), host: "zynox.click"))
precondition(!AstraServerTrust.accepts(makeTrust(anchored: true), host: "other.invalid"))
let accepted = AstraServerTrust.accepts(makeTrust(anchored: true), host: "zynox.click")
precondition(accepted == (CommandLine.arguments[4] == "allow"))
print("[PASS] actual Apple SecTrust chain + hostname + pin boundary")
'''
            script = folder / 'TrustBoundary.swift'
            script.write_text(code, encoding='utf-8')
            subprocess.run(['swiftc', str(script), '-o', str(folder / 'trust-boundary')], check=True, timeout=60)
            wrong_pin = base64.b64encode(hashlib.sha256((folder / 'wrong-host.der').read_bytes()).digest()).decode()
            for name, expected_pin, result in [('cert', pin, 'allow'), ('cert', 'not-the-fixture-pin', 'deny'),
                                               ('wrong-host', wrong_pin, 'deny')]:
                subprocess.run([str(folder / 'trust-boundary'), str(folder / (name + '.der')), str(folder / 'ca.der'),
                    expected_pin, result], check=True, timeout=30)


if __name__ == '__main__': unittest.main()
