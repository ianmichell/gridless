import AppKit
import CommandAPI
import Darwin
import Foundation
import TeslaPlugin

struct LoginFailure: CommandFailure {
  let message: String
  init(_ message: String) { self.message = message }
}

/// Accept only a bounded localhost callback for this login. Never log the request or code.
enum LocalCallback {
  static func login(_ service: FleetLogin, client: String) async throws -> String {
    let state = UUID().uuidString
    let url = try service.authorization(client: client, state: state)
    let server = socket(AF_INET, SOCK_STREAM, 0)
    let unavailable = LoginFailure(
      "Cannot listen on localhost port 8765. Close other setup sessions.")
    guard server >= 0 else { throw unavailable }
    defer { close(server) }
    var address = sockaddr_in()
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_family = sa_family_t(AF_INET)
    address.sin_port = UInt16(8765).bigEndian
    address.sin_addr.s_addr = inet_addr("127.0.0.1")
    let bound = withUnsafePointer(to: &address) { pointer in
      pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        bind(server, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    guard bound == 0, listen(server, 4) == 0, fcntl(server, F_SETFL, O_NONBLOCK) == 0 else {
      throw unavailable
    }
    guard await MainActor.run(body: { NSWorkspace.shared.open(url) }) else {
      throw LoginFailure("Could not open Tesla sign-in.")
    }
    let deadline = ContinuousClock.now.advanced(by: .seconds(300))
    while ContinuousClock.now < deadline {
      try Task.checkCancellation()
      let peer = accept(server, nil, nil)
      if peer < 0 {
        try await Task.sleep(for: .milliseconds(100))
        continue
      }
      defer { close(peer) }
      guard let request = try await receive(peer), let code = try parse(request, state: state)
      else { continue }
      var flag: Int32 = 1
      if setsockopt(peer, SOL_SOCKET, SO_NOSIGPIPE, &flag, socklen_t(MemoryLayout<Int32>.size)) == 0
      {
        let response =
          "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\nReturn to GridLess to finish connecting."
        _ = response.withCString { send(peer, $0, response.utf8.count, 0) }
      }
      return code
    }
    throw LoginFailure("Tesla login timed out. Run setup again.")
  }

  private static func receive(_ peer: Int32) async throws -> String? {
    let deadline = ContinuousClock.now.advanced(by: .seconds(3))
    var buffer = [UInt8](repeating: 0, count: 2048)
    var data = Data()
    while data.count < 16384, ContinuousClock.now < deadline {
      let count = recv(peer, &buffer, 2048, MSG_DONTWAIT)
      if count < 0 && errno == EAGAIN {
        try await Task.sleep(for: .milliseconds(25))
        continue
      }
      guard count > 0 else { return nil }
      data.append(contentsOf: buffer.prefix(count))
      if data.range(of: Data("\r\n\r\n".utf8)) != nil { return String(data: data, encoding: .utf8) }
    }
    return nil
  }

  static func parse(_ request: String, state: String) throws -> String? {
    let lines = request.components(separatedBy: "\r\n")
    let parts = lines[0].split(separator: " ")
    let hosts = lines.dropFirst().filter { $0.lowercased().hasPrefix("host:") }
    guard hosts.count == 1, hosts.first?.lowercased() == "host: localhost:8765",
      parts.count == 3, parts[0] == "GET", parts[1].hasPrefix("/callback?"),
      let items = URLComponents(string: String(parts[1]))?.queryItems
    else { return nil }
    func unique(_ name: String) -> String? {
      let matched = items.filter { $0.name == name }
      return matched.count == 1 ? matched.first?.value : nil
    }
    guard unique("state") == state else { return nil }
    guard !items.contains(where: { $0.name == "error" }), let code = unique("code"), !code.isEmpty
    else {
      throw LoginFailure("Tesla did not grant access. Check Energy Product Information permission.")
    }
    return code
  }
}
