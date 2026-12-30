import CommonCrypto
import CryptoKit
import Foundation

/// PINs, keys and signatures. Everything here uses Apple's own cryptography.
enum Signing {
    static let shortestPIN = 6
    /// How often the PIN is mixed, so that each guess takes time. Version 1.0 used the old number.
    static let rounds: UInt32 = 600_000, oldRounds: UInt32 = 210_000

    static func key(from pin: String, salt: Data, rounds: UInt32 = rounds) throws -> SymmetricKey {
        var out = [UInt8](repeating: 0, count: 32)
        let secret = Array(pin.utf8).map { Int8(bitPattern: $0) }
        let status = salt.withUnsafeBytes { s in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), secret, secret.count, s.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                 CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds, &out, out.count)
        }
        guard status == kCCSuccess else { throw AppError.problem("Could not read the PIN.") }
        return SymmetricKey(data: out)
    }

    /// Stored instead of the PIN, so the PIN itself is never written to disk.
    static func check(_ key: SymmetricKey) -> Data { Data(HMAC<SHA256>.authenticationCode(for: Data("pin-check".utf8), using: key)) }

    static func newSalt() -> Data { Data((0..<16).map { _ in UInt8.random(in: .min ... .max) }) }

    static func seal(_ privateKey: Curve25519.Signing.PrivateKey, with key: SymmetricKey) throws -> Data {
        guard let sealed = try AES.GCM.seal(privateKey.rawRepresentation, using: key).combined else { throw AppError.problem("Could not protect the signing key.") }
        return sealed
    }

    static func open(_ sealed: Data, with key: SymmetricKey) throws -> Curve25519.Signing.PrivateKey {
        do {
            return try Curve25519.Signing.PrivateKey(rawRepresentation: AES.GCM.open(AES.GCM.SealedBox(combined: sealed), using: key))
        } catch { throw AppError.wrongPIN }
    }

    static func isValid(_ signature: Data, for payload: String, publicKey: Data) -> Bool {
        (try? Curve25519.Signing.PublicKey(rawRepresentation: publicKey))?.isValidSignature(signature, for: Data(payload.utf8)) ?? false
    }

    /// A short code printed on the certificate, such as 4F2A-91BC-7D03-E5A8.
    static func code(for signatures: [Data]) -> String {
        let hex = SHA256.hash(data: signatures.reduce(Data(), +)).prefix(8).map { String(format: "%02X", $0) }.joined()
        return stride(from: 0, to: 16, by: 4).map { i in String(hex.dropFirst(i).prefix(4)) }.joined(separator: "-")
    }
}

extension Word {
    private struct Content: Encodable {
        let tamil, also, english, explanation, kind, gender, scientific, country, region, locality, religion, community, note, standard, picture: String
        let meanings, subjects: [String]
    }

    /// What an expert signs: everything the word page says about the word, and its picture. Changing any of it cancels the approval.
    var signedContent: String {
        Library.json(Content(tamil: tamil, also: also, english: english, explanation: explanation, kind: kind.rawValue, gender: gender.rawValue,
                             scientific: scientific, country: country, region: region, locality: locality, religion: religion, community: community,
                             note: note, standard: standardTamil, picture: picture, meanings: meanings, subjects: subjects))
    }
}
