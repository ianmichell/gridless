import CloudKit
import GridLessCore

extension Reading {
  /// Encodes a local observation without provider credentials.
  public func record(in zone: CKRecordZone.ID) -> CKRecord {
    let record = CKRecord(recordType: "Reading", recordID: .init(recordName: id, zoneID: zone))
    record["provider"] = source.discriminator
    record["source"] = source.id.uuidString
    record["flow"] = observation.flow.rawValue
    record["startUTC"] = observation.startUTC
    record["unit"] = observation.quantity.components.unit
    record["amount"] = observation.quantity.components.value
    record["seconds"] = observation.quantity.components.duration
    record["origin"] = observation.origin.rawValue
    return record
  }
}
