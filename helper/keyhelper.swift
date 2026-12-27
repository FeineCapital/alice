import Foundation
import Security

// Holds Alice's Claude key in the Keychain. macOS ties a key to the exact program that saved it, so this program is
// built once and never again: Alice can then be updated without macOS asking for a password each time.
// It answers only the signed Alice app, and never shows a pop-up.
//   keyhelper get   writes the key to a pipe
//   keyhelper set   reads the key from standard input
//   keyhelper clear removes it
func quit(_ c: Int32) -> Never { exit(c) }

func calledByAlice() -> Bool {
    var code: SecCode?, req: SecRequirement?
    let rule = "identifier \"__BUNDLE_ID__\" and certificate leaf = H\"__CERT__\""
    guard SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributePid: getppid()] as CFDictionary, [], &code) == errSecSuccess, let code,
          SecRequirementCreateWithString(rule as CFString, [], &req) == errSecSuccess else { return false }
    return SecCodeCheckValidity(code, [], req) == errSecSuccess
}

guard CommandLine.arguments.count == 2, calledByAlice(), isatty(1) == 0 else { quit(2) }
SecKeychainSetUserInteractionAllowed(false)
let item: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "__BUNDLE_ID__.key", kSecAttrAccount as String: "anthropic"]
switch CommandLine.arguments[1] {
case "get":
    var q = item, out: AnyObject?
    q[kSecReturnData as String] = true
    guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { quit(3) }
    FileHandle.standardOutput.write(d)
case "set":
    let d = FileHandle.standardInput.readDataToEndOfFile()
    guard !d.isEmpty, d.count < 1000 else { quit(4) }
    if SecItemUpdate(item as CFDictionary, [kSecValueData as String: d] as CFDictionary) != errSecSuccess {
        var q = item
        q[kSecValueData as String] = d; q[kSecAttrLabel as String] = "Alice Claude key"
        guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else { quit(5) }
    }
case "clear": SecItemDelete(item as CFDictionary)
default: quit(2)
}
