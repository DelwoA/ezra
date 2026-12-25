/// Why what was learned cannot be used. Nothing is learned then either, and no file is written over.
public enum MemoryError: Error, Equatable {
    /// A later build has written a file.
    case newerVersion
    /// The file with the user's own words cannot be read. Without it, nobody knows which words were to be forgotten.
    case damaged
}
