// Signs an update: swift sign-update.swift <version> <Joindow.zip>, with the private key on standard input.
// It signs the same words that `Release.message` in the app checks.
import CryptoKit
import Foundation
guard CommandLine.arguments.count == 3, let line = readLine(), let raw = Data(base64Encoded: line), let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw),
      let zip = FileManager.default.contents(atPath: CommandLine.arguments[2]) else { FileHandle.standardError.write(Data("usage: sign-update.swift <version> <zip>, with the key on standard input\n".utf8)); exit(1) }
let hash = SHA256.hash(data: zip).map { String(format: "%02x", $0) }.joined()
print(try key.signature(for: Data("Joindow \(CommandLine.arguments[1]) \(hash)".utf8)).base64EncodedString())
