#!/usr/bin/env swift

import CryptoKit
import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    exit(1)
}

let args = CommandLine.arguments
guard args.count >= 2 else {
    fail("Usage: ed25519-tool.swift <keygen | sign <input> <output.sig> | verify <input> <sig> <publicKeyBase64>>")
}

switch args[1] {
case "keygen":
    let privateKey = Curve25519.Signing.PrivateKey()
    let privBase64 = privateKey.rawRepresentation.base64EncodedString()
    let pubBase64 = privateKey.publicKey.rawRepresentation.base64EncodedString()
    print("UPDATE_SIGNING_PRIVATE_KEY (store ONLY in GitHub Actions Secrets, never commit):")
    print(privBase64)
    print("")
    print("iStatsUpdatePublicKey (paste into iStats/Resources/Info.plist):")
    print(pubBase64)

case "sign":
    guard args.count == 4 else {
        fail("Usage: ed25519-tool.swift sign <input-file> <output-sig-file>")
    }
    guard let privBase64 = ProcessInfo.processInfo.environment["UPDATE_SIGNING_PRIVATE_KEY"]?
        .trimmingCharacters(in: .whitespacesAndNewlines),
          !privBase64.isEmpty,
          let privData = Data(base64Encoded: privBase64, options: .ignoreUnknownCharacters),
          let privateKey = try? Curve25519.Signing.PrivateKey(rawRepresentation: privData) else {
        fail("UPDATE_SIGNING_PRIVATE_KEY is missing or not a valid base64 Ed25519 private key.")
    }

    let inputURL = URL(fileURLWithPath: args[2])
    let outputURL = URL(fileURLWithPath: args[3])
    do {
        let payload = try Data(contentsOf: inputURL, options: .mappedIfSafe)
        let signature = try privateKey.signature(for: payload)
        let encoded = signature.base64EncodedString() + "\n"
        try encoded.write(to: outputURL, atomically: true, encoding: .utf8)
    } catch {
        fail("Signing failed: \(error.localizedDescription)")
    }

case "verify":
    guard args.count == 5 else {
        fail("Usage: ed25519-tool.swift verify <input-file> <sig-file> <public-key-base64>")
    }
    let inputURL = URL(fileURLWithPath: args[2])
    let sigURL = URL(fileURLWithPath: args[3])
    let pubBase64 = args[4].trimmingCharacters(in: .whitespacesAndNewlines)

    guard let pubData = Data(base64Encoded: pubBase64, options: .ignoreUnknownCharacters),
          let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: pubData) else {
        fail("Invalid base64 Ed25519 public key.")
    }

    do {
        let payload = try Data(contentsOf: inputURL, options: .mappedIfSafe)
        let sigText = try String(contentsOf: sigURL, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let sigData = Data(base64Encoded: sigText, options: .ignoreUnknownCharacters),
              sigData.count == 64 else {
            fail("Signature file is not a valid 64-byte base64 Ed25519 signature.")
        }
        guard publicKey.isValidSignature(sigData, for: payload) else {
            fail("Ed25519 signature verification failed.")
        }
        print("Signature valid.")
    } catch {
        fail("Verification failed: \(error.localizedDescription)")
    }

default:
    fail("Unknown subcommand '\(args[1])'. Expected keygen, sign, or verify.")
}
