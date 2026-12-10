// SPDX-License-Identifier: Apache-2.0

import CryptoKit
import SightActorsCore

/// Chooses which copy of a data file the app uses: the copy bundled with it, or a refreshed copy (architecture §11).
///
/// A pure function of what it is given: it reads no file, no network and no clock, and logs nothing. Every comparison
/// of a digest or a signature is CryptoKit's own. In order:
///
/// 1. The bundled copy: its size, then its digest against the one compiled into the app, then the reader. If any of
///    these fails, no copy is used, whatever was refreshed: the app itself is not whole.
/// 2. With no refreshed copy offered, the bundled copy is used.
/// 3. The refreshed copy: its size, then its signature over the label, its kind and its bytes, then the reader, then
///    its sequence. It must be higher than the bundled copy's (the bundled copy itself, offered again, is simply the
///    bundled copy), and not lower than the newest file of its kind used before; with that same sequence it must be
///    that same file. If any of these fails, the bundled copy is used.
///
/// The copy in use becomes the newest of its kind if its sequence is higher.
public enum DataFileChooser {
    /// The choice for one kind of data file, from a bundled copy that is already paired with a digest, with the public
    /// keys compiled into this build. Inside this module only: a caller that could pair any bytes with any digest
    /// could vouch for a bundled copy itself, so outside it the one way in is the overload that takes the compiled
    /// entry.
    static func choose<File: SignedDataFile>(
        _ type: File.Type,
        bundled: BundledDataFile,
        refreshed: RefreshedDataFile?,
        accepted: AcceptedDataFiles
    ) -> DataFileChoice<File> {
        choose(type, bundled: bundled, refreshed: refreshed, accepted: accepted, keys: .compiled)
    }

    /// The choice for one kind of data file, from the bundled copy's bytes as the app read them and the entry of
    /// `CompiledDigests` for that file, with the public keys compiled into this build. An entry whose digest is not
    /// 64 lower-case hex digits matches no bytes, so no copy is used, as for any other digest that differs.
    ///
    /// This is the only way in from outside the module, and that is on purpose. The digest that vouches for the
    /// bundled copy is the build's own entry in `CompiledDigests`, written in the source and kept in step with the
    /// file by `Scripts/check`. There is no public way to pair bytes with a digest a caller computed from them, which
    /// would vouch for any bytes at all, so no caller can pass a copy off as the one the build was made with.
    public static func choose<File: SignedDataFile>(
        _ type: File.Type,
        bundledBytes: [UInt8],
        compiledDigest: CompiledDigest,
        refreshed: RefreshedDataFile?,
        accepted: AcceptedDataFiles
    ) -> DataFileChoice<File> {
        guard let digest = compiledDigest.digest else {
            return DataFileChoice(inUse: nil, outcome: .bundledDigestMismatch, accepted: accepted)
        }
        let bundled = BundledDataFile(bytes: bundledBytes, digest: digest)
        return choose(type, bundled: bundled, refreshed: refreshed, accepted: accepted, keys: .compiled)
    }

    /// The choice, with these keys. Only tests pass keys other than the compiled ones.
    static func choose<File: SignedDataFile>(
        _: File.Type,
        bundled: BundledDataFile,
        refreshed: RefreshedDataFile?,
        accepted: AcceptedDataFiles,
        keys: DataFileKeys
    ) -> DataFileChoice<File> {
        let newestBefore = accepted[File.kind]
        guard bundled.bytes.count <= File.byteLimit else {
            return DataFileChoice(inUse: nil, outcome: .bundledTooLarge, accepted: accepted)
        }
        guard SHA256.hash(data: bundled.bytes) == bundled.digest.bytes else {
            return DataFileChoice(inUse: nil, outcome: .bundledDigestMismatch, accepted: accepted)
        }
        let bundledFile: File
        do throws(File.Refusal) {
            bundledFile = try File.read(bundled.bytes)
        } catch {
            return DataFileChoice(inUse: nil, outcome: .bundledInvalid(error), accepted: accepted)
        }

        let bundledInUse = DataFileChoice<File>.InUse(
            file: bundledFile,
            identity: RegistryIdentity(sequence: bundledFile.sequence, digest: bundled.digest)
        )
        var accepted = accepted
        accepted.use(bundledInUse.identity, of: File.kind)
        guard let refreshed else {
            return DataFileChoice(inUse: bundledInUse, outcome: .bundled, accepted: accepted)
        }

        let (outcome, refreshedInUse) = check(
            refreshed,
            as: File.self,
            bundled: bundledInUse.identity,
            newestBefore: newestBefore,
            keys: keys
        )
        guard let refreshedInUse else {
            return DataFileChoice(inUse: bundledInUse, outcome: outcome, accepted: accepted)
        }
        accepted.use(refreshedInUse.identity, of: File.kind)
        return DataFileChoice(inUse: refreshedInUse, outcome: outcome, accepted: accepted)
    }

    /// The refreshed copy's checks, in order, and the file if it is to be used.
    private static func check<File: SignedDataFile>(
        _ refreshed: RefreshedDataFile,
        as _: File.Type,
        bundled: RegistryIdentity,
        newestBefore: RegistryIdentity?,
        keys: DataFileKeys
    ) -> (DataFileOutcome<File.Refusal>, DataFileChoice<File>.InUse?) {
        guard refreshed.bytes.count <= File.byteLimit else { return (.refreshedTooLarge, nil) }
        switch DataFileSignature.check(refreshed.signature, over: refreshed.bytes, as: File.kind, keys: keys) {
        case .noKey: return (.refreshedNoKey, nil)
        case .notVerified: return (.refreshedNotVerified, nil)
        case .verified: break
        }
        let file: File
        do throws(File.Refusal) {
            file = try File.read(refreshed.bytes)
        } catch {
            return (.refreshedInvalid(error), nil)
        }

        let hash = SHA256.hash(data: refreshed.bytes)
        if let refusal = sequenceRefusal(of: file, hash: hash, bundled: bundled, newestBefore: newestBefore) {
            return (refusal, nil)
        }
        // A SHA-256 digest is always 32 bytes, so this always makes one; if it did not, the copy would not be used.
        guard let digest = RegistryDigest(bytes: Array(hash)) else { return (.refreshedNotVerified, nil) }
        let identity = RegistryIdentity(sequence: file.sequence, digest: digest)
        return (.refreshed, DataFileChoice.InUse(file: file, identity: identity))
    }

    /// Why a refreshed copy that verified and read whole is not used for its sequence, or `nil` if it may be. It must
    /// be newer than the bundled copy, and not older than the newest file of its kind used before; with that one's
    /// sequence, it must be that file. The bundled copy itself, offered again, is just the bundled copy.
    private static func sequenceRefusal<File: SignedDataFile>(
        of file: File,
        hash: SHA256Digest,
        bundled: RegistryIdentity,
        newestBefore: RegistryIdentity?
    ) -> DataFileOutcome<File.Refusal>? {
        let sequence = file.sequence
        guard sequence >= bundled.sequence else { return .refreshedOlderThanBundled }
        guard sequence > bundled.sequence else {
            return hash == bundled.digest.bytes ? .bundled : .refreshedSameSequenceAsBundled
        }
        guard let newestBefore else { return nil }
        guard sequence >= newestBefore.sequence else { return .refreshedOlderThanAccepted }
        guard sequence > newestBefore.sequence || hash == newestBefore.digest.bytes else {
            return .refreshedSameSequenceAsAccepted
        }
        return nil
    }
}
