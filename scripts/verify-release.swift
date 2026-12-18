// swift scripts/verify-release.swift /path/to/installed/BitMatch.app dist
// Independently verify the release with the trusted app's public key, without Keychain access.
import CryptoKit
import Foundation

func reject(_ reason: String) -> Never {
    FileHandle.standardError.write(Data("Verification failed: \(reason)\n".utf8))
    exit(1)
}

guard CommandLine.arguments.count == 3,
      let app = Bundle(path: CommandLine.arguments[1]),
      let id = app.bundleIdentifier, id == "io.github.qkdeoddl12.BitMatch",
      let publicKey = app.object(forInfoDictionaryKey: "SUPublicEDKey") as? String,
      let keyData = Data(base64Encoded: publicKey)
else { reject("Pass a trusted BitMatch bundle and the release directory") }

let key = try Curve25519.Signing.PublicKey(rawRepresentation: keyData)
let files = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
let feed = try Data(contentsOf: files.appendingPathComponent("appcast.xml"))
let archive = try Data(contentsOf: files.appendingPathComponent("BitMatch.zip"))
let marker = Data("<!-- sparkle-signatures:".utf8)
guard let split = feed.range(of: marker, options: .backwards) else { reject("Unsigned feed") }
let content = feed.prefix(upTo: split.lowerBound)
let footer = String(decoding: feed[split.upperBound...], as: UTF8.self).split(separator: "\n")
guard let encoded = footer.first(where: { $0.hasPrefix("edSignature: ") }),
      let signature = Data(base64Encoded: String(encoded.dropFirst("edSignature: ".count))),
      key.isValidSignature(signature, for: content) else { reject("Invalid feed signature") }

let root = try XMLDocument(data: content, options: [.nodeLoadExternalEntitiesNever])
func field(_ path: String) -> String {
    guard let values = try? root.nodes(forXPath: "/rss/channel/" + path),
          values.count == 1, let value = values.first?.stringValue else { reject(path) }
    return value
}
let version = field("item/sparkle:shortVersionString")
let url = "https://github.com/qkdeoddl12/BitMatch/releases/download/v\(version)/BitMatch.zip"
guard field("sparkle:bundleIdentifier") == id, field("item/enclosure/@url") == url,
      field("item/enclosure/@length") == String(archive.count),
      let sig = Data(base64Encoded: field("item/enclosure/@sparkle:edSignature")),
      key.isValidSignature(sig, for: archive) else { reject("Archive, URL or bundle identifier") }
print("Verified signed feed and ZIP for BitMatch \(version) (\(field("item/sparkle:version")))")
