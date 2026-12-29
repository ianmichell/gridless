/// A one-day household energy estimate. Inputs are consecutive completed civil days,
/// oldest first, in kWh. The host keeps source selection and validation separate.
package protocol DailyLoadModel: Plugin {
  static func predict(history: [Double]) -> Double
}
