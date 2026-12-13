import XCTest
@testable import Runner

final class RunnerTests: XCTestCase {
  func testExactWidgetURLs() {
    XCTAssertEqual(RenewalRoute(rawValue: "vpstellyou://widget/due")?.destination, "due")
    XCTAssertEqual(RenewalRoute(rawValue: "vpstellyou://widget/costs")?.destination, "costs")
    for url in [
      "vpstellyou://widget/due/", "vpstellyou://widget/due?", "vpstellyou://widget/costs#x",
      "vpstellyou://widget/%64ue", "vpstellyou://Widget/due", "vpstellyou://user@widget/due",
      "vpstellyou://widget:80/due", "https://widget/due",
    ] {
      XCTAssertNil(RenewalRoute(rawValue: url), url)
    }
  }

  private let json = """
    {"locale":"zh","days":[
      {"date":"2026-03-08","due":2,"review":1,"amount":null,"items":[
        {"date":"2026-03-10","name":"private-name","amount":null,"extra":"private"}]},
      {"date":"2026-03-09","due":1,"review":2,"amount":"约 ¥100.50","items":[]}
    ]}
    """

  func testSnapshotUsesLocalDaysAndExpires() throws {
    let snapshot = try XCTUnwrap(RenewalSnapshot.decode(Data(json.utf8)))
    let calendar = Calendar(identifier: .gregorian)
    let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 12)))
    let entries = snapshot.schedule(from: now)
    XCTAssertEqual(entries.map { $0.day?.due }, [2, 1, nil])
    let midnight = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 9)))
    XCTAssertEqual(entries[1].date, midnight)
    XCTAssertEqual(snapshot.schedule(from: midnight).first?.day?.amount, "约 ¥100.50")
    XCTAssertNil(snapshot.schedule(from: entries[2].date).first?.day)
  }

  func testOnlyWidgetFieldsPersistAndBadDatesFail() throws {
    let snapshot = try XCTUnwrap(RenewalSnapshot.decode(Data(json.utf8)))
    let saved = try JSONEncoder().encode(snapshot)
    XCTAssertFalse(String(decoding: saved, as: UTF8.self).contains("private"))
    XCTAssertNil(snapshot.days.first?.items.first?.projected)
    for invalid in ["2026-03-08", "2026-03-11", "2026-02-30", "2026-3-9"] {
      let bad = json.replacingOccurrences(of: "2026-03-09", with: invalid)
      XCTAssertNil(RenewalSnapshot.decode(Data(bad.utf8)))
    }
    let cleared = RenewalSnapshot.decode(Data(#"{"locale":"en","days":[]}"#.utf8))
    XCTAssertEqual(cleared?.days.count, 0)
  }
}
