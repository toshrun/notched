// The bytes of a file that scripts/embed-profiles.sh compiled in: base64 in lines, so no file's text is ever read as
// Swift.
import Foundation

/// The bytes that `base64` holds, in lines as `scripts/embed-profiles.sh` writes them; nil when it holds any character
/// outside the base64 alphabet other than a line feed.
package func embeddedFileBytes(base64: String) -> [UInt8]? {
  Data(base64Encoded: base64.replacingOccurrences(of: "\n", with: "")).map { [UInt8]($0) }
}
