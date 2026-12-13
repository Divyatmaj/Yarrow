import CryptoKit
import Foundation

/// The parts of updating that decide whether a download can be trusted.
public enum AppUpdate {
    /// Public half of the key that signs releases (see scripts/update-key.swift).
    static let publicKey = "QCQ7czjNzCr9QyDsAa3PMH/PXaBiDmHPI0REXBUocwY="

    /// True when the file was signed with our private key and hasn't changed since.
    public static func isAuthentic(_ file: Data, signature: Data, key: String? = nil) -> Bool {
        guard let raw = Data(base64Encoded: key ?? publicKey),
              let verifier = try? Curve25519.Signing.PublicKey(rawRepresentation: raw),
              let text = String(data: signature, encoding: .utf8),
              let sig = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return false }
        return verifier.isValidSignature(sig, for: file)
    }

    /// "v0.10.0" is newer than "0.9.1". Anything that isn't plain numbers is never newer.
    public static func isNewer(_ candidate: String, than current: String) -> Bool {
        guard var a = parts(candidate), var b = parts(current) else { return false }
        while a.count < b.count { a.append(0) }
        while b.count < a.count { b.append(0) }
        return b.lexicographicallyPrecedes(a)
    }

    public static func plain(_ version: String) -> String { version.hasPrefix("v") ? String(version.dropFirst()) : version }

    private static func parts(_ version: String) -> [Int]? {
        let found = plain(version).split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        return found.contains(nil) ? nil : found.compactMap { $0 }
    }
}
