"""Execute the actual counter implementation with isolated Keychain functions.

Only the Security boundary and request-signing dependencies are replaced. The
counter parsing, queue serialization, server-floor admission and write ordering
are production method bodies, not a copy of the arithmetic under test.
"""
from pathlib import Path
import os
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class RequestCounterFloorTests(unittest.TestCase):
    def test_counter_floor_is_monotonic_durable_and_strictly_parsed(self):
        compiler = shutil.which('swiftc')
        distribution = os.environ.get('ASTRA_SWIFT_WSL_DISTRIBUTION')
        if compiler:
            command, translate = [compiler], str
            execute = lambda p: [str(p)]
        elif os.name == 'nt' and distribution:
            compiler = subprocess.check_output(['wsl', '-d', distribution, '--', 'bash', '-lc',
                'command -v swiftc'], text=True).strip()
            command = ['wsl', '-d', distribution, '--', compiler]
            def translate(p):
                p = str(Path(p).resolve()).replace('\\', '/')
                return '/mnt/' + p[0].lower() + p[2:]
            execute = lambda p: ['wsl', '-d', distribution, '--', translate(p)]
        else:
            self.skipTest('requires Swift; WSL enables this check on Windows')
        production = (ROOT/'ThreeOneOSFive/helpers/RequestProofService.swift').read_text(encoding='utf-8')
        source = '''import Foundation
typealias OSStatus = Int32
typealias CFDictionary = [String: Any]
typealias CFTypeRef = Any
let kSecClass="class", kSecClassGenericPassword="password", kSecAttrAccount="account"
let kSecReturnData="return", kSecMatchLimit="limit", kSecMatchLimitOne="one"
let kSecValueData="data", kSecAttrAccessible="accessible"
let kSecAttrAccessibleWhenUnlockedThisDeviceOnly="unlocked-this-device"
let errSecSuccess:OSStatus=0, errSecItemNotFound:OSStatus = -25300
enum DeviceIdentityError:Error { case invalidIdentity, keychain(OSStatus) }
enum CounterFixture {
    static var value:Data?
    static var writeStatus:OSStatus=0
}
func SecItemCopyMatching(_ query:CFDictionary,_ result:UnsafeMutablePointer<CFTypeRef?>)->OSStatus {
    guard let value=CounterFixture.value else { return errSecItemNotFound }
    result.pointee=value; return errSecSuccess
}
func SecItemUpdate(_ query:CFDictionary,_ values:CFDictionary)->OSStatus {
    if CounterFixture.writeStatus != errSecSuccess { return CounterFixture.writeStatus }
    guard CounterFixture.value != nil else { return errSecItemNotFound }
    CounterFixture.value=values[kSecValueData] as? Data; return errSecSuccess
}
func SecItemAdd(_ values:CFDictionary,_ result:UnsafeMutablePointer<CFTypeRef?>?)->OSStatus {
    if CounterFixture.writeStatus != errSecSuccess { return CounterFixture.writeStatus }
    CounterFixture.value=values[kSecValueData] as? Data; return errSecSuccess
}
func CFGetTypeID(_ number:NSNumber)->Int { String(cString:number.objCType)=="c" ? 1 : 2 }
func CFBooleanGetTypeID()->Int { 1 }
'''
        source += production[production.index('public final class RequestProofService {'):
                             production.index('    public func generateNonce()')]
        source += '\n}\n'
        with tempfile.TemporaryDirectory() as folder:
            actual = Path(folder)/'Counter.swift'
            actual.write_text(source, encoding='utf-8')
            binary = Path(folder)/'counter-check'
            subprocess.run(command+['-swift-version','5',translate(actual),
                translate(ROOT/'Tests/RequestCounterFloorSelfCheck.swift'),'-o',translate(binary)],check=True)
            subprocess.run(execute(binary),check=True)


if __name__ == '__main__':
    unittest.main()
