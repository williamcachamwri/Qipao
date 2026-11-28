#!/usr/bin/env swift
import CryptoKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: sign-eddsa.swift <archive-path>\n", stderr)
    exit(1)
}

let archivePath = CommandLine.arguments[1]
var seedBase64 = ProcessInfo.processInfo.environment["SPARKLE_EDDSA_PRIVATE_KEY"]?
    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

if seedBase64.isEmpty {
    let envPath = (NSHomeDirectory() as NSString).appendingPathComponent(".config/qipao/signing.env")
    if let content = try? String(contentsOfFile: envPath, encoding: .utf8) {
        for line in content.splitlinesCompat {
            if line.hasPrefix("export SPARKLE_EDDSA_PRIVATE_KEY=") {
                var value = String(line.dropFirst("export SPARKLE_EDDSA_PRIVATE_KEY=".count))
                value = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"' \t\r\n"))
                seedBase64 = value
                break
            }
        }
    }
}

guard !seedBase64.isEmpty, let secretData = Data(base64Encoded: seedBase64) else {
    fputs("Error: Missing or invalid base64 SPARKLE_EDDSA_PRIVATE_KEY\n", stderr)
    exit(1)
}

let seed: Data
if secretData.count == 32 {
    seed = secretData
} else if secretData.count == 64 || secretData.count == 96 {
    seed = secretData.prefix(32)
} else {
    fputs("Error: Unexpected Ed25519 key byte length (\(secretData.count))\n", stderr)
    exit(1)
}

let privateKey = try Curve25519.Signing.PrivateKey(rawRepresentation: seed)
let archiveData = try Data(contentsOf: URL(fileURLWithPath: archivePath))
let signature = try privateKey.signature(for: archiveData)
print(signature.base64EncodedString())

private extension String {
    var splitlinesCompat: [Substring] {
        split(whereSeparator: \.isNewline)
    }
}
