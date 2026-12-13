// Signs updates so the app can tell they came from us. The private key stays in ~/Keys/yarrow, never in the repo.
//   swift scripts/update-key.swift new             make the key (refuses to replace one) and print the public half
//   swift scripts/update-key.swift sign <file>     write <file>.sig
import CryptoKit
import Foundation

let keyURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Keys/yarrow/update-key")
func stop(_ m: String) -> Never { FileHandle.standardError.write(Data((m + "\n").utf8)); exit(1) }
let args = CommandLine.arguments

switch args.dropFirst().first {
case "new":
    if FileManager.default.fileExists(atPath: keyURL.path) { stop("A key already exists at \(keyURL.path)") }
    let key = Curve25519.Signing.PrivateKey()
    try FileManager.default.createDirectory(at: keyURL.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    guard FileManager.default.createFile(atPath: keyURL.path, contents: Data(key.rawRepresentation.base64EncodedString().utf8),
                                         attributes: [.posixPermissions: 0o600]) else { stop("Couldn't write the key") }
    print(key.publicKey.rawRepresentation.base64EncodedString())
case "sign":
    guard args.count == 3 else { stop("Which file?") }
    guard let text = try? String(contentsOf: keyURL, encoding: .utf8), let raw = Data(base64Encoded: text),
          let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else { stop("No usable key at \(keyURL.path)") }
    let file = URL(fileURLWithPath: args[2])
    let signature = try key.signature(for: Data(contentsOf: file))
    try Data(signature.base64EncodedString().utf8).write(to: file.appendingPathExtension("sig"))
    print("Signed \(file.lastPathComponent) with public key \(key.publicKey.rawRepresentation.base64EncodedString())")
default:
    stop("Use: new, or sign <file>")
}
