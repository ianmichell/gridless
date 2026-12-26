import CloudKit
import Foundation

public enum Provider: String, Sendable { case octopus, tesla }
public enum Flow: String, Sendable {
  case gridImport, gridExport, batteryCharge, batteryDischarge, homeLoad, evCharge, solar
}

public enum Quantity: Equatable, Sendable {
  case energy(wh: Double, seconds: Int64)
  case power(watts: Double)

  var components: (unit: String, value: Double, duration: Int64) {
    switch self {
    case .energy(let wh, let seconds): ("Wh", wh, seconds)
    case .power(let watts): ("W", watts, 0)
    }
  }
}

public enum DataError: Error { case invalidReading, unsupportedSchema, invalidTariff }

public struct TariffPeriod: Sendable {
  public let code: String
  public let start: Date
  public let end: Date?
  public let pencePerKWh: Decimal

  public init(code: String, start: Date, end: Date?, pencePerKWh: Decimal) throws {
    guard !code.isEmpty, end.map({ $0 > start }) ?? true, !pencePerKWh.isNaN else {
      throw DataError.invalidTariff
    }
    self.code = code
    self.start = start
    self.end = end
    self.pencePerKWh = pencePerKWh
  }

  public func contains(_ date: Date) -> Bool {
    date >= start && (end.map { date < $0 } ?? true)
  }
}

public struct Reading: Equatable, Sendable {
  public let provider: Provider
  // Stable alias assigned once per physical source. Never a meter serial or account ID.
  public let source: UUID
  public let flow: Flow
  public let startUTC: Int64
  public let quantity: Quantity

  public init(provider: Provider, source: UUID, flow: Flow, startUTC: Int64, quantity: Quantity)
    throws
  {
    let fields = quantity.components
    guard fields.value.isFinite, fields.value >= 0,
      fields.unit == "W" || fields.duration > 0,
      !startUTC.addingReportingOverflow(fields.duration).overflow
    else {
      throw DataError.invalidReading
    }
    self.provider = provider
    self.source = source
    self.flow = flow
    self.startUTC = startUTC
    self.quantity = quantity
  }

  public var id: String {
    "v1-\(provider.rawValue)-\(source)-\(flow.rawValue)-\(quantity.components.unit)-\(startUTC)"
  }

  public func record(in zone: CKRecordZone.ID) -> CKRecord {
    let record = CKRecord(recordType: "Reading", recordID: .init(recordName: id, zoneID: zone))
    record["provider"] = provider.rawValue
    record["source"] = source.uuidString
    record["flow"] = flow.rawValue
    record["startUTC"] = startUTC
    record["unit"] = quantity.components.unit
    record["amount"] = quantity.components.value
    record["seconds"] = quantity.components.duration
    return record
  }
}
