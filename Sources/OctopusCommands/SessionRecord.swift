import Foundation
import GridLessCore

extension OctopusSample {
  /// Transcribe a supplier-confirmed window. Never interpret missing amounts as zero.
  static func session(_ fields: [String]) throws -> FlexEvent {
    let parser = ISO8601DateFormatter()
    guard (5...7).contains(fields.count), let kind = FlexEvent.Kind(rawValue: fields[1]),
      let start = parser.date(from: fields[2]), let end = parser.date(from: fields[3]),
      ["yes", "no", "unknown"].contains(fields[4])
    else { throw SampleError.usage }
    var tokens: Int?
    var credit: Decimal?
    if fields.count >= 6, fields[5] != "-" {
      guard let amount = Int(fields[5]) else { throw SampleError.usage }
      tokens = amount
    }
    if fields.count == 7, fields[6] != "-" {
      guard fields[6].wholeMatch(of: /[0-9]+(?:\.[0-9]+)?/) != nil,
        let amount = Decimal(string: fields[6], locale: Locale(identifier: "en_US_POSIX"))
      else { throw SampleError.usage }
      credit = amount
    }
    return try FlexEvent(
      code: "manual." + fields[0], kind: kind, start: start, end: end,
      participating: fields[4] == "unknown" ? nil : fields[4] == "yes", tokens: tokens,
      creditPence: credit)
  }
}
