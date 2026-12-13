/// Arithmetic for the kernel's running totals, such as bytes written by a process.
public enum Counter {
    /// How much a total grew between two readings. macOS now and then reports a total that has dropped
    /// below zero, which reads as an enormous positive number; such a reading is nil, not a real amount.
    public static func growth(from old: UInt64, to new: UInt64) -> UInt64? {
        guard old <= UInt64(Int64.max), new <= UInt64(Int64.max), new >= old else { return nil }
        return new - old
    }
}
