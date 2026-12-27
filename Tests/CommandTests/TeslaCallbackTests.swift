import Testing

@testable import TeslaCommands

@Test func callbackRejectsCrossSiteAndAmbiguousRequests() throws {
  func callback(_ target: String, host: String = "localhost:8765") throws -> String? {
    try LocalCallback.parse(
      "GET " + target + " HTTP/1.1\r\nHost: " + host + "\r\n\r\n", state: "expected")
  }
  let valid = "/callback?code=a%2Bb&state=expected"
  try #expect(callback(valid) == "a+b")
  try #expect(callback(valid, host: "example.com") == nil)
  try #expect(callback(valid + "&state=expected") == nil)
  try #expect(callback("/callback?code=bad&state=other") == nil)
  try #expect(callback("/other?code=bad&state=expected") == nil)
  #expect(throws: LoginFailure.self) { try callback(valid + "&code=second") }
  #expect(throws: LoginFailure.self) {
    try callback("/callback?state=expected&error=access_denied")
  }
}
