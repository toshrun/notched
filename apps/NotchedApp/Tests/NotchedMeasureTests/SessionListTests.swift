// The Report's session list: each session named by its day and the parts its answers finish, never by its file.
import Foundation
import NotchedCore
import Testing

@testable import NotchedMeasure

struct SessionListTests {
  /// A log of `CarryOnFixture.header()` answered while `going` holds, every answer outward.
  private static func log(while going: (ObserverRun) -> Bool) throws -> [UInt8] {
    var run = try ObserverRun(header: try CarryOnFixture.header())
    while going(run), run.next() != nil { run.record(.positive, milliseconds: 900) }
    return try run.logBytes()
  }

  /// A log stopped after its first answer in block 4, answered once for the whole test run.
  private static let stoppedInBlock4 = Result { try log { $0.records.last?.block != 4 } }
  /// A log with every trial answered, answered once for the whole test run.
  private static let finished = Result { try log { _ in true } }

  /// A file of no trial log at all.
  private static let unreadable = Array("not a log\n".utf8)

  @Test func theListNamesEachSessionByItsDayAndItsParts() throws {
    let stopped = try Self.stoppedInBlock4.get()
    let finished = try Self.finished.get()
    try withTemporaryStorageRoot {
      let first = try CarryOnFixture.write(finished, as: "2026-12-19-1.jsonl")
      let second = try CarryOnFixture.write(stopped, as: "2026-12-19-2.jsonl")
      let alone = try CarryOnFixture.write(stopped, as: "2026-12-18-1.jsonl")
      let broken = try CarryOnFixture.write(Self.unreadable, as: "2026-12-17-1.jsonl")
      let logs = Storage.sessionLogs()
      #expect(logs.map(\.lastPathComponent) == [second, first, alone, broken].map(\.lastPathComponent))

      let entry = try Storage.readSession(alone)
      #expect(entry.day == "2026-12-18" && entry.blocksDone == 3 && entry.blocks == 8)
      #expect(entry.modelIdentifier == CarryOnFixture.fit.key.modelIdentifier)
      #expect(throws: (any Error).self) { try Storage.readSession(broken) }

      let rows = Storage.sessionRows(Storage.sessionFiles(logs))
      #expect(rows.map(\.url) == logs)
      #expect(rows.map(\.title) == ["19 December b", "19 December a", "18 December", "17 December"])
      #expect(rows.map(\.detail) == ["3 of 8 parts", "8 of 8 parts", "3 of 8 parts", "Not readable"])
      #expect(rows.map(\.readable) == [true, true, true, false])
      for row in rows {
        let name = Storage.sessionName(row.url)
        #expect(!row.title.contains(name) && !row.detail.contains(name) && !row.title.contains(".jsonl"))
      }
    }
  }

  @Test func aListOverTwoYearsNamesTheYear() {
    func file(_ name: String, done: Int) -> SessionFile {
      let url = URL(fileURLWithPath: "/tmp/sessions/\(name).jsonl")
      let entry = SessionEntry(
        url: url, day: String(name.prefix(10)), blocksDone: done, blocks: 8, modelIdentifier: "Mac15,6")
      return SessionFile(url: url, entry: entry)
    }
    let overTwo = Storage.sessionRows([file("2027-01-02-1", done: 8), file("2026-12-19-1", done: 2)])
    #expect(overTwo.map(\.title) == ["2 January 2027", "19 December 2026"])
    #expect(overTwo.map(\.detail) == ["8 of 8 parts", "2 of 8 parts"])
    let inOne = Storage.sessionRows([file("2026-12-19-1", done: 8), file("2026-12-18-1", done: 8)])
    #expect(inOne.map(\.title) == ["19 December", "18 December"])
  }
}
