public enum MIDIEventDelivery {
    /// Attempts all note-offs after a transport error, skips note-ons after
    /// the first error, and throws that first error after the batch is handled.
    public static func sendBestEffort(_ events: [ScheduledMIDIEvent],
                                     using send: (ScheduledMIDIEvent) throws -> Void) throws {
        var firstError: Error?
        for event in events {
            if firstError != nil, event.kind == .noteOn { continue }
            do {
                try send(event)
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        if let firstError { throw firstError }
    }
}
