import Foundation
import os

/// Qwen and Whisper are separate processes. Their peak checks must account
/// for each other and for the editor (including its embedding model). Keep
/// small reservations during process start so two concurrent starts cannot
/// both spend the same remaining allowance. All units here are bytes.
struct LocalModelBudget: Sendable {
  enum Worker: Sendable {
    case tutor, speech
    var allowance: UInt64 { self == .tutor ? 880_000_000 : 550_000_000 }
  }

  private struct Entry: Sendable {
    let worker: Worker
    var sampled: UInt64 = 0
    var reserved: UInt64 { max(worker.allowance, sampled) }
  }

  static let shared = LocalModelBudget()
  static let totalLimit: UInt64 = 3_000_000_000
  static let workerLimit: UInt64 = 2_500_000_000
  private let ledger = OSAllocatedUnfairLock(initialState: [UUID: Entry]())

  func reserve(_ worker: Worker, editorBytes: UInt64?) throws -> UUID {
    guard let editorBytes, editorBytes < Self.totalLimit else { throw AssistantFailure.memory }
    return try ledger.withLock { entries in
      let reserved = entries.values.reduce(UInt64(0)) { $0 + $1.reserved }
      guard reserved + worker.allowance < Self.workerLimit,
            editorBytes + reserved + worker.allowance < Self.totalLimit,
            worker != .speech || editorBytes + worker.allowance < 2_250_000_000
      else { throw AssistantFailure.memory }
      let id = UUID()
      entries[id] = Entry(worker: worker)
      return id
    }
  }

  /// Return the observed combined usage, without counting the editor twice.
  /// Refuse a request when even a single worker exceeds the old safety limit.
  func sample(_ id: UUID, bytes: UInt64, editorBytes: UInt64) throws -> UInt64 {
    try ledger.withLock { entries in
      guard let entry = entries[id], bytes < Self.workerLimit, editorBytes < Self.totalLimit else {
        throw AssistantFailure.memory
      }
      let other = entries.reduce(UInt64(0)) { $0 + ($1.key == id ? 0 : $1.value.sampled) }
      let workers = bytes + other
      guard workers < Self.workerLimit, workers + editorBytes < Self.totalLimit,
            entry.worker != .speech || bytes + editorBytes < 2_250_000_000
      else { throw AssistantFailure.memory }
      entries[id]?.sampled = bytes
      return workers + editorBytes
    }
  }

  func release(_ id: UUID) {
    ledger.withLock { $0[id] = nil }
  }

  var running: Int { ledger.withLock { $0.count } }
}
