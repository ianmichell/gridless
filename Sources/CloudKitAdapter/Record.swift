import CloudKit
import GridLessCore

extension Reading {
  /// Encodes a local observation without provider credentials.
  public func record(in zone: CKRecordZone.ID) -> CKRecord {
    let record = CKRecord(recordType: "Reading", recordID: .init(recordName: id, zoneID: zone))
    record["provider"] = source.discriminator
    record["source"] = source.id.uuidString
    record["device"] = observation.point.device.id.uuidString
    record["channel"] = observation.point.channel
    record["metric"] = observation.quantity.metric.rawValue
    record["kind"] = observation.quantity.kind.rawValue
    record["direction"] = observation.direction?.rawValue
    record["startUTC"] = observation.startUTC
    record["unit"] = observation.quantity.unit
    record["amount"] = observation.quantity.value
    record["seconds"] = observation.quantity.seconds
    record["origin"] = observation.origin.rawValue
    return record
  }
}
