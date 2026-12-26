import Foundation
import GridLessCore
import Security

/// Keychain failures expose a status code only, never the credential.
public enum CredentialError: Error {
  case unavailable(OSStatus)
  case invalid
}

/// A generic password scoped to one provider connection in the local login Keychain.
public actor Keychain {
  private let source: Source

  public init(source: Source) { self.source = source }

  private var key: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "org.gridless.credentials." + source.discriminator,
      kSecAttrAccount as String: source.id.uuidString,
      kSecAttrSynchronizable as String: false,
    ]
  }

  /// Create or rotate one secret without deleting the previous item first.
  public func save(_ value: String) throws {
    guard !value.isEmpty, !value.contains(where: { $0.isWhitespace }) else {
      throw CredentialError.invalid
    }
    let data = [kSecValueData as String: Data(value.utf8)]
    let status = SecItemAdd(key.merging(data) { _, new in new } as CFDictionary, nil)
    if status == errSecDuplicateItem {
      let updated = SecItemUpdate(key as CFDictionary, data as CFDictionary)
      guard updated == errSecSuccess else { throw CredentialError.unavailable(updated) }
    } else if status != errSecSuccess {
      throw CredentialError.unavailable(status)
    }
  }

  /// Retrieve only when preparing a request. No fallback to files or the environment.
  public func read() throws -> String {
    var query = key
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    guard status == errSecSuccess else { throw CredentialError.unavailable(status) }
    guard let data = result as? Data, let value = String(data: data, encoding: .utf8),
      !value.isEmpty
    else { throw CredentialError.invalid }
    return value
  }
}
