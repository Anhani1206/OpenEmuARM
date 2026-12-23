// Copyright (c) 2022, OpenEmu Team
//
// Redistribution and use in source and binary forms, with or without
// modification, are permitted provided that the following conditions are met:
//     * Redistributions of source code must retain the above copyright
//       notice, this list of conditions and the following disclaimer.
//     * Redistributions in binary form must reproduce the above copyright
//       notice, this list of conditions and the following disclaimer in the
//       documentation and/or other materials provided with the distribution.
//     * Neither the name of the OpenEmu Team nor the
//       names of its contributors may be used to endorse or promote products
//       derived from this software without specific prior written permission.
//
// THIS SOFTWARE IS PROVIDED BY OpenEmu Team ''AS IS'' AND ANY
// EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
// WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
// DISCLAIMED. IN NO EVENT SHALL OpenEmu Team BE LIABLE FOR ANY
// DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
// (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
// LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND
// ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
// (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
// SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

import Foundation
import CryptoKit
import OpenEmuKit // Crypto.SHA1

enum ArchiveHelper {
    
    @available(macOS 10.15, *)
    private static func hashPath(_ path: String) -> String {
        return Insecure.SHA1.hash(data: Data(path.utf8)).compactMap { String(format: "%02x", $0) }.joined()
    }
    
    static func temporaryDirectoryForDecompressionOfFile(at url: URL, withHash fileHash: String? = nil) -> URL {
        var finalHash: String
        if #available(macOS 10.15, *) {
            finalHash = hashPath(url.path)
        } else {
            finalHash = Crypto.SHA1.digest(string: url.path)
        }
        
        if let fileHash = fileHash {
            finalHash += "_\(fileHash)"
        }
        
        let folder = Bundle.main.bundleIdentifier ?? "OpenEmu"
        
        let fm = FileManager.default
        let folderURL = fm.temporaryDirectory.appendingPathComponent(folder, isDirectory: true).appendingPathComponent(finalHash, isDirectory: true)
        
        do {
            try fm.createDirectory(at: folderURL, withIntermediateDirectories: true)
        } catch {
            DLog("Couldn't create temp directory \(folderURL.path), \(error)")
            return fm.temporaryDirectory
        }
        
        return folderURL
    }
    
    /// Decompresses a file in an archive to a temporary directory.
    /// - Parameter url: A file URL specifying the archive file to decompress.
    /// - Parameter index: The entry index of the file to be extracted.
    /// - Parameter hash: A `String` which uniquely describes the file to be extracted, e.g. its cryptographic hash.
    /// - Parameter didDecompress: Upon return, contains `true` if the file was extracted successfully,
    /// or `false` if the archive was invalid or if the file has been extracted before.
    /// - Returns: A file URL pointing to the extracted file.
    static func decompressFileInArchive(at url: URL, atIndex index: Int = 0, withHash hash: String? = nil, didDecompress: UnsafeMutablePointer<ObjCBool>? = nil) -> URL? {
        
        didDecompress?.pointee = false
        
        let entryIndex = Int32(index)
        
        // we check for known compression types for the ROM at the path
        // if we detect one, we decompress it and store it in the temporary directory at a known location
        
        guard let archive = XADArchive.oe_archiveForFile(at: url),
              archive.numberOfEntries() > entryIndex
        else { return nil }
        
        // XADMaster identifies some legit Mega Drive as LZMA archives
        let formatName = archive.formatName()
        if formatName == "MacBinary" ||
            formatName == "LZMA_Alone" ||
            formatName == "ISO 9660" ||
            formatName == "NDS"
        {
            return nil
        }
        
        if !archive.entryHasSize(entryIndex) ||
            archive.uncompressedSize(ofEntry: entryIndex) == 0 ||
            archive.entryIsEncrypted(entryIndex) ||
            archive.entryIsDirectory(entryIndex) ||
            archive.entryIsArchive(entryIndex)
        {
            return nil
        }
        
        let folder = temporaryDirectoryForDecompressionOfFile(at: url, withHash: hash)
        var tmpURL = folder.appendingPathComponent(archive.name(ofEntry: entryIndex))
        if tmpURL.pathExtension.count == 0,
           url.pathExtension.count > 0
        {
            // we need an extension
            tmpURL = tmpURL.appendingPathComponent(url.pathExtension)
        }
        
        let fm = FileManager.default
        if fm.fileExists(atPath: tmpURL.path),
           !tmpURL.isDirectory
        {
            DLog("Found existing decompressed ROM for path \(url.path)")
            return tmpURL
        }
        
        let success = archive.oe_extractEntry(entryIndex, as: tmpURL.path, deferDirectories: false, dataFork: true, resourceFork: false)
        
        if !success {
            try? fm.removeItem(at: folder)
            return nil
        }
        
        didDecompress?.pointee = true
        return tmpURL
    }
    
    /// Decompresses an archive to the given directory.
    /// - Parameter url: A file URL specifying the archive file to decompress.
    /// - Parameter directory: A file URL specifying the directory to which the archive’s content should be extracted.
    /// - Returns: The file name of the first entry in the archive.
    @discardableResult
    static func decompressFileInArchive(at url: URL, toDirectory directory: URL) -> String? {
        let archive = XADArchive.oe_archiveForFile(at: url)
        
        let fileName = archive?.name(ofEntry: 0)
        archive?.extract(to: directory.path)
        
        return fileName
    }
}
@objc(OEROMPatchApplier)
public final class ROMPatchApplier: NSObject {
    private enum PatchError: LocalizedError {
        case unsupportedFormat
        case invalidPatch
        case sourceMismatch
        case outputTooLarge
        case unreadableROM

        var errorDescription: String? {
            switch self {
            case .unsupportedFormat:
                return "Choose an IPS, BPS, or UPS patch file."
            case .invalidPatch:
                return "The patch file is damaged or has an invalid format."
            case .sourceMismatch:
                return "This patch does not match the selected ROM, or its checksum is invalid."
            case .outputTooLarge:
                return "The patched ROM would be larger than 512 MB."
            case .unreadableROM:
                return "The selected ROM file could not be read."
            }
        }
    }

    private static let maximumROMSize = 512 * 1024 * 1024

    /// Returns the extension of the ROM data that will be patched. For archived
    /// ROMs, use the archive entry's extension instead of the archive extension.
    @objc(sourceFileExtensionForROMURL:archiveIndex:)
    public class func sourceFileExtension(forROMURL romURL: URL, archiveIndex: NSNumber?) -> String? {
        let sourceURL: URL
        if let archiveIndex = archiveIndex?.intValue {
            guard let extractedURL = ArchiveHelper.decompressFileInArchive(
                at: romURL,
                atIndex: archiveIndex
            ) else {
                return nil
            }
            sourceURL = extractedURL
        } else {
            sourceURL = romURL
        }

        let fileExtension = sourceURL.pathExtension.lowercased()
        return fileExtension.isEmpty ? nil : fileExtension
    }

    @objc(applyPatchAtURL:toROMURL:archiveIndex:sourceHash:outputURL:error:)
    public class func applyPatch(
        at patchURL: URL,
        toROMURL romURL: URL,
        archiveIndex: NSNumber?,
        sourceHash: String?,
        outputURL: URL
    ) throws {
        let sourceURL: URL
        if let archiveIndex = archiveIndex?.intValue {
            guard let extractedURL = ArchiveHelper.decompressFileInArchive(
                at: romURL,
                atIndex: archiveIndex,
                withHash: sourceHash
            ) else {
                throw PatchError.unreadableROM
            }
            sourceURL = extractedURL
        } else {
            sourceURL = romURL
        }

        let source = try Data(contentsOf: sourceURL, options: .mappedIfSafe)
        let patch = try Data(contentsOf: patchURL, options: .mappedIfSafe)
        let result: Data
        switch patchURL.pathExtension.lowercased() {
        case "ips": result = try applyIPS(patch, to: source)
        case "bps": result = try applyBPS(patch, to: source)
        case "ups": result = try applyUPS(patch, to: source)
        default: throw PatchError.unsupportedFormat
        }

        guard outputURL.standardizedFileURL != sourceURL.standardizedFileURL,
              outputURL.standardizedFileURL != romURL.standardizedFileURL,
              outputURL.standardizedFileURL != patchURL.standardizedFileURL else {
            throw CocoaError(.fileWriteFileExists)
        }
        try result.write(to: outputURL, options: .atomic)
    }

    private static func applyIPS(_ patch: Data, to source: Data) throws -> Data {
        let bytes = [UInt8](patch)
        guard bytes.count >= 8, Array(bytes[0..<5]) == Array("PATCH".utf8) else {
            throw PatchError.invalidPatch
        }

        var output = [UInt8](source)
        var cursor = 5
        while cursor + 3 <= bytes.count {
            let offset = Int(bytes[cursor]) << 16 | Int(bytes[cursor + 1]) << 8 | Int(bytes[cursor + 2])
            cursor += 3
            if offset == 0x454F46 {
                if cursor + 3 == bytes.count {
                    let newSize = Int(bytes[cursor]) << 16 | Int(bytes[cursor + 1]) << 8 | Int(bytes[cursor + 2])
                    guard newSize <= maximumROMSize else { throw PatchError.outputTooLarge }
                    output = Array(output.prefix(newSize))
                    if output.count < newSize { output.append(contentsOf: repeatElement(0, count: newSize - output.count)) }
                } else if cursor != bytes.count {
                    throw PatchError.invalidPatch
                }
                return Data(output)
            }

            guard cursor + 2 <= bytes.count else { throw PatchError.invalidPatch }
            let length = Int(bytes[cursor]) << 8 | Int(bytes[cursor + 1])
            cursor += 2
            if length == 0 {
                guard cursor + 3 <= bytes.count else { throw PatchError.invalidPatch }
                let runLength = Int(bytes[cursor]) << 8 | Int(bytes[cursor + 1])
                let value = bytes[cursor + 2]
                cursor += 3
                guard runLength > 0 else { throw PatchError.invalidPatch }
                try ensureIPSSize(offset: offset, length: runLength)
                if output.count < offset + runLength {
                    output.append(contentsOf: repeatElement(0, count: offset + runLength - output.count))
                }
                output.replaceSubrange(offset..<(offset + runLength), with: repeatElement(value, count: runLength))
            } else {
                guard cursor + length <= bytes.count else { throw PatchError.invalidPatch }
                try ensureIPSSize(offset: offset, length: length)
                if output.count < offset + length {
                    output.append(contentsOf: repeatElement(0, count: offset + length - output.count))
                }
                output.replaceSubrange(offset..<(offset + length), with: bytes[cursor..<(cursor + length)])
                cursor += length
            }
        }
        throw PatchError.invalidPatch
    }

    private static func ensureIPSSize(offset: Int, length: Int) throws {
        guard offset >= 0, length > 0, offset <= maximumROMSize - length else {
            throw PatchError.outputTooLarge
        }
    }

    private static func applyBPS(_ patch: Data, to source: Data) throws -> Data {
        let bytes = [UInt8](patch)
        guard bytes.count >= 19, Array(bytes[0..<4]) == Array("BPS1".utf8) else {
            throw PatchError.invalidPatch
        }
        let patchEnd = bytes.count - 12
        guard crc32(bytes, count: bytes.count - 4) == readUInt32(bytes, at: bytes.count - 4) else {
            throw PatchError.invalidPatch
        }
        guard crc32([UInt8](source)) == readUInt32(bytes, at: bytes.count - 12) else {
            throw PatchError.sourceMismatch
        }

        var cursor = 4
        let sourceSize = try readBPSNumber(bytes, cursor: &cursor, limit: patchEnd)
        let targetSizeValue = try readBPSNumber(bytes, cursor: &cursor, limit: patchEnd)
        let metadataSize = try readBPSNumber(bytes, cursor: &cursor, limit: patchEnd)
        guard sourceSize == UInt64(source.count), targetSizeValue <= UInt64(maximumROMSize),
              metadataSize <= UInt64(patchEnd - cursor) else {
            if sourceSize != UInt64(source.count) { throw PatchError.sourceMismatch }
            throw PatchError.invalidPatch
        }
        cursor += Int(metadataSize)

        let targetSize = Int(targetSizeValue)
        let sourceBytes = [UInt8](source)
        var output = [UInt8](repeating: 0, count: targetSize)
        var outputOffset = 0
        var sourceRelative = 0
        var targetRelative = 0

        while cursor < patchEnd {
            let action = try readBPSNumber(bytes, cursor: &cursor, limit: patchEnd)
            let type = action & 3
            let lengthValue = (action >> 2) + 1
            guard lengthValue <= UInt64(maximumROMSize),
                  outputOffset <= targetSize - Int(lengthValue) else {
                throw PatchError.invalidPatch
            }
            let length = Int(lengthValue)

            switch type {
            case 0: // SourceRead: copy from the source at the current output offset.
                guard outputOffset + length <= sourceBytes.count else { throw PatchError.invalidPatch }
                output.replaceSubrange(outputOffset..<(outputOffset + length), with: sourceBytes[outputOffset..<(outputOffset + length)])
            case 1: // TargetRead: copy literal bytes from the patch.
                guard cursor + length <= patchEnd else { throw PatchError.invalidPatch }
                output.replaceSubrange(outputOffset..<(outputOffset + length), with: bytes[cursor..<(cursor + length)])
                cursor += length
            case 2: // SourceCopy: copy from a relative source offset.
                sourceRelative = try advancedOffset(sourceRelative, by: readBPSSignedNumber(bytes, cursor: &cursor, limit: patchEnd))
                guard sourceRelative >= 0, sourceRelative <= sourceBytes.count - length else { throw PatchError.invalidPatch }
                output.replaceSubrange(outputOffset..<(outputOffset + length), with: sourceBytes[sourceRelative..<(sourceRelative + length)])
                sourceRelative += length
            default: // TargetCopy: bytewise copy allows overlapping ranges.
                targetRelative = try advancedOffset(targetRelative, by: readBPSSignedNumber(bytes, cursor: &cursor, limit: patchEnd))
                guard targetRelative >= 0, targetRelative < outputOffset else { throw PatchError.invalidPatch }
                for index in 0..<length {
                    let readIndex = targetRelative + index
                    guard readIndex < outputOffset + index else { throw PatchError.invalidPatch }
                    output[outputOffset + index] = output[readIndex]
                }
                targetRelative += length
            }
            outputOffset += length
        }

        guard outputOffset == targetSize,
              crc32(output) == readUInt32(bytes, at: bytes.count - 8) else {
            throw PatchError.invalidPatch
        }
        return Data(output)
    }

    private static func applyUPS(_ patch: Data, to source: Data) throws -> Data {
        let bytes = [UInt8](patch)
        guard bytes.count >= 18, Array(bytes[0..<4]) == Array("UPS1".utf8) else {
            throw PatchError.invalidPatch
        }
        let patchEnd = bytes.count - 12
        guard crc32(bytes, count: bytes.count - 4) == readUInt32(bytes, at: bytes.count - 4) else {
            throw PatchError.invalidPatch
        }

        var cursor = 4
        let inputSize = try readBPSNumber(bytes, cursor: &cursor, limit: patchEnd)
        let outputSize = try readBPSNumber(bytes, cursor: &cursor, limit: patchEnd)
        guard inputSize <= UInt64(maximumROMSize), outputSize <= UInt64(maximumROMSize) else {
            throw PatchError.outputTooLarge
        }

        let forward: Bool
        if UInt64(source.count) == inputSize {
            forward = true
        } else if UInt64(source.count) == outputSize {
            forward = false
        } else {
            throw PatchError.sourceMismatch
        }

        let expectedSourceCRC = readUInt32(bytes, at: forward ? bytes.count - 12 : bytes.count - 8)
        let expectedTargetCRC = readUInt32(bytes, at: forward ? bytes.count - 8 : bytes.count - 12)
        let sourceBytes = [UInt8](source)
        guard crc32(sourceBytes) == expectedSourceCRC else { throw PatchError.sourceMismatch }

        let targetSize = Int(forward ? outputSize : inputSize)
        var workingBytes = [UInt8](repeating: 0, count: max(sourceBytes.count, targetSize))
        workingBytes.replaceSubrange(0..<sourceBytes.count, with: sourceBytes)

        var offset = 0
        while cursor < patchEnd {
            let skip = try readBPSNumber(bytes, cursor: &cursor, limit: patchEnd)
            guard skip <= UInt64(maximumROMSize), offset <= maximumROMSize - Int(skip) else {
                throw PatchError.invalidPatch
            }
            offset += Int(skip)
            while cursor < patchEnd {
                let xorByte = bytes[cursor]
                cursor += 1
                if xorByte == 0 {
                    offset += 1
                    break
                }
                guard offset < workingBytes.count else { throw PatchError.invalidPatch }
                workingBytes[offset] ^= xorByte
                offset += 1
            }
        }

        let output = Array(workingBytes.prefix(targetSize))
        guard crc32(output) == expectedTargetCRC else { throw PatchError.invalidPatch }
        return Data(output)
    }

    private static func readBPSNumber(_ bytes: [UInt8], cursor: inout Int, limit: Int) throws -> UInt64 {
        var result: UInt64 = 0
        var shift: UInt64 = 1
        for _ in 0..<10 {
            guard cursor < limit else { throw PatchError.invalidPatch }
            let value = UInt64(bytes[cursor])
            cursor += 1
            let (part, overflow1) = (value & 0x7F).multipliedReportingOverflow(by: shift)
            let (sum, overflow2) = result.addingReportingOverflow(part)
            guard !overflow1, !overflow2 else { throw PatchError.invalidPatch }
            result = sum
            if value & 0x80 != 0 { return result }
            let (nextShift, overflow3) = shift.multipliedReportingOverflow(by: 128)
            let (nextResult, overflow4) = result.addingReportingOverflow(nextShift)
            guard !overflow3, !overflow4 else { throw PatchError.invalidPatch }
            shift = nextShift
            result = nextResult
        }
        throw PatchError.invalidPatch
    }

    private static func readBPSSignedNumber(_ bytes: [UInt8], cursor: inout Int, limit: Int) throws -> Int {
        let value = try readBPSNumber(bytes, cursor: &cursor, limit: limit)
        let magnitude = value >> 1
        guard magnitude <= UInt64(Int.max) else { throw PatchError.invalidPatch }
        return value & 1 == 0 ? Int(magnitude) : -Int(magnitude)
    }

    private static func advancedOffset(_ offset: Int, by delta: Int) throws -> Int {
        let (result, overflow) = offset.addingReportingOverflow(delta)
        guard !overflow else { throw PatchError.invalidPatch }
        return result
    }

    private static func readUInt32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8 | UInt32(bytes[offset + 2]) << 16 | UInt32(bytes[offset + 3]) << 24
    }

    private static func crc32(_ bytes: [UInt8], count: Int? = nil) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in bytes.prefix(count ?? bytes.count) {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                crc = crc & 1 == 1 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1
            }
        }
        return ~crc
    }
}
