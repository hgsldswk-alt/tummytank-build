import Foundation

enum BackupImport {
    static let byteLimit = 16 * 1024 * 1024
    private static let recordLimit = 256 * 1024
    private static let stringLimit = 96 * 1024

    static func read(_ url: URL) throws -> TankData {
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard info.isRegularFile == true, let size = info.fileSize else { throw TankStorageError.invalid }
        guard size <= byteLimit else { throw TankStorageError.tooLarge }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var bytes = Data()
        while let chunk = try handle.read(upToCount: min(64 * 1024, byteLimit - bytes.count + 1)),
              !chunk.isEmpty {
            guard chunk.count <= byteLimit - bytes.count else { throw TankStorageError.tooLarge }
            bytes.append(chunk)
        }
        try checkLimits(bytes)
        return try TankStorage.decode(bytes)
    }

    private static func checkLimits(_ bytes: Data) throws {
        var quoted = false, escaped = false
        var stringStart = 0, objects = 0, separators = 0
        var starts: [Int] = []
        for (index, byte) in bytes.enumerated() {
            guard byte != 0 else { throw TankStorageError.invalid }
            if quoted {
                guard index - stringStart <= stringLimit else { throw TankStorageError.tooLarge }
                if escaped { escaped = false }
                else if byte == 92 { escaped = true }
                else if byte == 34 { quoted = false }
                continue
            }
            switch byte {
            case 34:
                quoted = true
                stringStart = index
            case 123, 91:
                starts.append(index)
                if byte == 123 { objects += 1 }
                guard starts.count <= 12, objects <= 100_000 else { throw TankStorageError.tooLarge }
            case 125, 93:
                guard let start = starts.popLast() else { throw TankStorageError.invalid }
                let item = starts.count >= 2 || (starts.count == 1 && byte == 125)
                if item && index - start > recordLimit { throw TankStorageError.tooLarge }
            case 44:
                separators += 1
                guard separators <= 1_000_000 else { throw TankStorageError.tooLarge }
            default: break
            }
        }
    }
}
