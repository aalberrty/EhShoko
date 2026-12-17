/// An `Identifiable` enum with raw values is identified by them.
extension Identifiable where Self: RawRepresentable {
    public var id: RawValue { rawValue }
}
