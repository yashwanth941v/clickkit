import Foundation

/// Minimal stderr logger. When launched from Finder / `open`, stderr is
/// discarded; run from a terminal with TFRC_DEBUG=1 to see diagnostics.
func log(_ message: String) {
    FileHandle.standardError.write(Data("[TwoFingerRightClick] \(message)\n".utf8))
}
