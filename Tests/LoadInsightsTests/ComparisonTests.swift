import LoadInsights
import Testing

@Test func modelsNeverTrainOnTheTargetOrBridgeMissingDays() throws {
  var days: [Double?] = (0..<84).map { Double(10 + $0 % 7) }
  days[83] = 44
  let result = try #require(Comparison(dailyKWh: days))
  #expect(result.scores.count == 3)
  for score in result.scores {
    #expect(abs(score.lastPrediction - 16) < 0.000001)
    #expect(abs(score.meanAbsoluteError - 1) < 0.000001)
  }
  days[40] = nil
  #expect(Comparison(dailyKWh: days) == nil)
}

@Test func regressionLearnsANonWeeklyTrend() throws {
  let days = (0..<84).map { Double(20 + $0 + $0 % 4) }
  let result = try #require(Comparison(dailyKWh: days))
  let lag = try #require(result.scores.first { $0.model == "weekly-lag-v1" })
  let fit = try #require(result.scores.first { $0.model == "lag-regression-v1" })
  #expect(fit.meanAbsoluteError < lag.meanAbsoluteError)
  #expect(fit.lastPrediction > 100)
}

@Test func trendComparesAdjacentFourWeekMeansAndHandlesZero() throws {
  let previous = Array(repeating: 20.0, count: 28)
  let recent = Array(repeating: 15.0, count: 28)
  let earlier = Array(repeating: 0.0, count: 28)
  let trend = try #require(Comparison(dailyKWh: earlier + previous + recent))
  #expect(trend.previousMean == 20)
  #expect(trend.recentMean == 15)
  #expect(trend.percentChange == -25)
  let zero = try #require(Comparison(dailyKWh: previous + earlier + recent))
  #expect(zero.percentChange == nil)
}
