import Foundation
import Testing
@testable import GrizzyClawCore

@Suite("CronNextRun")
struct CronNextRunTests {
  private let eastern = TimeZone(identifier: "America/New_York")!

  @Test func latestDueDateFindsNightlyFireAfterLatePoll() {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = eastern

    var comps = DateComponents(year: 2026, month: 6, day: 15, hour: 23, minute: 0)
    let windowStart = cal.date(from: comps)!
    comps.minute = 35
    let now = cal.date(from: comps)!

    let fire = CronNextRun.latestDueDate(
      cron: "30 23 * * *",
      since: windowStart,
      through: now,
      timeZone: eastern
    )
    #expect(fire != nil)
    let fireComps = cal.dateComponents([.hour, .minute], from: fire!)
    #expect(fireComps.hour == 23)
    #expect(fireComps.minute == 30)
  }

  @Test func singleNextDateMissesWhenPollIsSecondsLate() {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = eastern

    let comps = DateComponents(year: 2026, month: 6, day: 15, hour: 23, minute: 30, second: 5)
    let now = cal.date(from: comps)!
    let probe = now.addingTimeInterval(-1)

    let next = CronNextRun.nextDate(cron: "30 23 * * *", from: probe, timeZone: eastern)
    #expect(next != nil)
    #expect(next! > now, "nextDate after 23:30:05 local jumps to tomorrow — old dueFireDate logic missed tonight")
  }

  @Test func localCronInterpretsWallClockNotUtc() {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = eastern

    var comps = DateComponents(year: 2026, month: 6, day: 15, hour: 18, minute: 0)
    let from = cal.date(from: comps)!
    let next = CronNextRun.nextDate(cron: "30 23 * * *", from: from, timeZone: eastern)
    #expect(next != nil)
    let nextComps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: next!)
    #expect(nextComps.year == 2026)
    #expect(nextComps.month == 6)
    #expect(nextComps.day == 15)
    #expect(nextComps.hour == 23)
    #expect(nextComps.minute == 30)
  }

  @Test func latestDueDateReturnsNilWhenNothingDueInWindow() {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = eastern

    var comps = DateComponents(year: 2026, month: 6, day: 15, hour: 22, minute: 0)
    let windowStart = cal.date(from: comps)!
    comps.hour = 23
    comps.minute = 20
    let now = cal.date(from: comps)!

    let fire = CronNextRun.latestDueDate(
      cron: "30 23 * * *",
      since: windowStart,
      through: now,
      timeZone: eastern
    )
    #expect(fire == nil)
  }

  @Test func latestDueDateNilWhenWindowStartsAfterFire() {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = eastern

    var comps = DateComponents(year: 2026, month: 6, day: 15, hour: 23, minute: 31)
    let windowStart = cal.date(from: comps)!
    comps.minute = 45
    let now = cal.date(from: comps)!

    let fire = CronNextRun.latestDueDate(
      cron: "30 23 * * *",
      since: windowStart,
      through: now,
      timeZone: eastern
    )
    #expect(fire == nil)
  }
}
