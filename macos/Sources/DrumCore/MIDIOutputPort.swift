/// A synchronous MIDI 1.0 transport. `CoreMIDIOutput` is the production
/// implementation; tests substitute recording fakes. Implementations must
/// treat `close()` as idempotent.
public protocol MIDIOutputPort: AnyObject {
    var outputName: String { get }
    func send(_ event: ScheduledMIDIEvent) throws
    func close()
}
