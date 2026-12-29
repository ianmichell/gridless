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

@Test func partialDayLearnsRemainingDemandWithoutCountingTheMorningTwice() throws {
  let pairs = (0..<56).map { index in
    let morning = Double(index % 10)
    return IntradayForecast.Example(used: morning, remaining: 10 + morning * 2)
  }
  let prediction = try #require(IntradayForecast(examples: pairs, observed: 6))
  #expect(abs(prediction.total - 28) < 0.0001)
  #expect(prediction.error < prediction.baselineError)
  #expect(prediction.range.lowerBound >= prediction.observed)
  #expect(IntradayForecast(examples: Array(pairs.dropFirst()), observed: 6) == nil)
}

@Test func flatMorningUsesRobustRemainderWhenRegressionIsWorse() throws {
  var pairs = Array(repeating: IntradayForecast.Example(used: 0, remaining: 12), count: 56)
  pairs[29] = .init(used: 0, remaining: 100)
  let forecast = try #require(IntradayForecast(examples: pairs, observed: 5))
  #expect(forecast.error > forecast.baselineError)
  #expect(forecast.total == 17)
}
