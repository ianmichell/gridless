import Darwin
import Foundation
import PluginAPI

/// Read a secret without echo or process arguments.
public enum Terminal {
  public static func prompt(_ label: String) throws -> String {
    var buffer = [CChar](repeating: 0, count: 512)
    defer { buffer.withUnsafeMutableBytes { _ = memset_s($0.baseAddress, $0.count, 0, $0.count) } }
    guard readpassphrase(label, &buffer, 512, RPP_REQUIRE_TTY) != nil,
      let value = buffer.withUnsafeBufferPointer({ ptr in
        ptr.baseAddress.flatMap { String(validatingCString: $0) }
      }),
      !value.isEmpty, value.utf8.count < 511
    else { throw ProviderError.invalidInput }
    return value
  }

}
