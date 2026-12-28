// Writes the .DS_Store that gives the disk image window its size, picture and icon positions.
// Finder does not reliably save one for a disk image, so make_installer.sh runs this instead:
//
//     swift Scripts/dmg_layout.swift <mount point>
//
// A .DS_Store is a small B-tree inside a buddy-allocated file. Everything here fits in one leaf.

import Foundation

let windowBounds = "{{200, 200}, {660, 504}}"  // The height includes the title bar.
let iconSize = 104
let iconPositions: [(name: String, x: UInt32, y: UInt32)] = [
    ("Applications", 480, 140),
    ("NotchIsland.app", 180, 140),
]

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: swift dmg_layout.swift <mount point>\n", stderr)
    exit(1)
}
let volume = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let background = volume.appendingPathComponent(".background/background.tiff")

func fourCharCode(_ code: String) -> UInt32 {
    code.utf8.reduce(0) { $0 << 8 | UInt32($1) }
}

extension Data {
    mutating func append<Number: FixedWidthInteger>(number value: Number) {
        Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) }
    }

    /// Almost every number in the file is a big-endian UInt32.
    mutating func append(long value: UInt32) {
        append(number: value)
    }

    mutating func append(code: String) {
        precondition(code.utf8.count == 4)
        append(contentsOf: code.utf8)
    }

    func padded(to size: Int) -> Data {
        precondition(count <= size, "Block of \(count) bytes does not fit in \(size)")
        return self + Data(count: size - count)
    }
}

func plist(_ value: [String: Any]) throws -> Data {
    try PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0)
}

/// Finder finds the background through an alias record, a format macOS reads but no longer writes.
/// Building it here also keeps the path of the project folder out of a file that gets published.
func aliasRecord(to file: URL, on volume: URL) throws -> Data {
    let folder = file.deletingLastPathComponent()
    let volumeValues = try volume.resourceValues(forKeys: [.volumeNameKey, .volumeCreationDateKey])
    let fileValues = try file.resourceValues(forKeys: [.creationDateKey])
    guard let volumeName = volumeValues.volumeName,
        let volumeDate = volumeValues.volumeCreationDate,
        let fileDate = fileValues.creationDate
    else { throw CocoaError(.fileReadUnknown) }

    func inode(_ url: URL) throws -> UInt32 {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return UInt32(truncatingIfNeeded: attributes[.systemFileNumber] as? Int ?? 0)
    }
    /// Classic Mac OS counted seconds from 1904.
    func macTime(_ date: Date) -> UInt32 {
        UInt32(date.timeIntervalSince1970 + 2_082_844_800)
    }
    func pascalString(_ string: String, size: Int) -> Data {
        (Data([UInt8(string.utf8.count)]) + Data(string.utf8)).padded(to: size)
    }
    func unicodeString(_ string: String) -> Data {
        var data = Data()
        data.append(number: UInt16(string.utf16.count))
        string.utf16.forEach { data.append(number: $0) }
        return data
    }

    var body = Data()
    body.append(number: UInt16(0))  // A file, not a folder.
    body.append(pascalString(volumeName, size: 28))
    body.append(long: macTime(volumeDate))
    body.append(contentsOf: "H+".utf8)
    body.append(number: UInt16(5))  // An ejectable disk.
    body.append(long: try inode(folder))
    body.append(pascalString(file.lastPathComponent, size: 64))
    body.append(long: try inode(file))
    body.append(long: macTime(fileDate))
    body.append(Data(count: 8))  // Creator and type codes.
    body.append(number: Int16(-1))  // Not a relative alias.
    body.append(number: Int16(-1))
    body.append(Data(count: 16))  // Volume flags, file system id and reserved bytes.

    func addTag(_ tag: Int16, _ value: Data) {
        body.append(number: tag)
        body.append(number: UInt16(value.count))
        body.append(value)
        if value.count % 2 == 1 { body.append(contentsOf: [0]) }
    }
    let folderName = folder.lastPathComponent
    addTag(0, Data(folderName.utf8))
    addTag(2, Data("\(volumeName):\(folderName):\0\(file.lastPathComponent)".utf8))
    addTag(14, unicodeString(file.lastPathComponent))
    addTag(15, unicodeString(volumeName))
    addTag(18, Data("/\(folderName)/\(file.lastPathComponent)".utf8))
    addTag(19, Data("/Volumes/\(volumeName)".utf8))
    addTag(-1, Data())

    var record = Data(count: 4)
    record.append(number: UInt16(body.count + 8))
    record.append(number: UInt16(2))  // Version.
    return record + body
}

let windowSettings = try plist([
    "WindowBounds": windowBounds,
    "ShowSidebar": false,
    "ContainerShowSidebar": false,
    "ShowToolbar": false,
    "ShowStatusBar": false,
    "ShowPathbar": false,
    "ShowTabView": false,
])
let iconViewSettings = try plist([
    "viewOptionsVersion": 1,
    "arrangeBy": "none",
    "iconSize": Double(iconSize),
    "textSize": 13.0,
    "gridSpacing": 100.0,
    "gridOffsetX": 0.0,
    "gridOffsetY": 0.0,
    "labelOnBottom": true,
    "showIconPreview": true,
    "showItemInfo": false,
    "backgroundType": 2,
    "backgroundColorRed": 1.0,
    "backgroundColorGreen": 1.0,
    "backgroundColorBlue": 1.0,
    "backgroundImageAlias": try aliasRecord(to: background, on: volume),
])

// Records have to be sorted by file name, then by code.
var records: [Data] = []

func addRecord(_ file: String, _ code: String, type: String, _ value: Data) {
    var record = Data()
    record.append(long: UInt32(file.utf16.count))
    for unit in file.utf16 {
        record.append(number: unit)
    }
    record.append(code: code)
    record.append(code: type)
    if type == "blob" {
        record.append(long: UInt32(value.count))
    }
    records.append(record + value)
}

addRecord(".", "bwsp", type: "blob", windowSettings)
addRecord(".", "icvl", type: "type", Data("icnv".utf8))
addRecord(".", "icvp", type: "blob", iconViewSettings)
addRecord(".", "vSrn", type: "long", Data([0, 0, 0, 1]))
for icon in iconPositions {
    var location = Data()
    location.append(long: icon.x)
    location.append(long: icon.y)
    location.append(long: 0xFFFF_FFFF)
    location.append(long: 0xFFFF_0000)
    addRecord(icon.name, "Iloc", type: "blob", location)
}

var leaf = Data()
leaf.append(long: 0)  // No child nodes.
leaf.append(long: UInt32(records.count))
records.forEach { leaf.append($0) }

var tree = Data()
tree.append(long: 2)  // The root node is block 2.
tree.append(long: 0)  // Levels above the leaves.
tree.append(long: UInt32(records.count))
tree.append(long: 1)  // Nodes.
tree.append(long: 0x1000)  // Page size.

// Blocks sit at multiples of their own size. An address is the offset plus the size's exponent.
let allocatorOffset: UInt32 = 0x800
let allocatorSize: UInt32 = 0x800
let blockAddresses: [UInt32] = [allocatorOffset | 11, 0x20 | 5, 0x1000 | 12]

var allocator = Data()
allocator.append(long: UInt32(blockAddresses.count))
allocator.append(long: 0)
for index in 0..<256 {
    allocator.append(long: index < blockAddresses.count ? blockAddresses[index] : 0)
}
allocator.append(long: 1)  // One directory entry, pointing at the tree in block 1.
allocator.append(contentsOf: [4])
allocator.append(code: "DSDB")
allocator.append(long: 1)
for exponent in 0..<32 {
    // 0x40 to 0x7FF and everything from 0x2000 up to 2 GB is free.
    if (6...10).contains(exponent) || (13...30).contains(exponent) {
        allocator.append(long: 1)
        allocator.append(long: UInt32(1) << UInt32(exponent))
    } else {
        allocator.append(long: 0)
    }
}

var header = Data()
header.append(code: "Bud1")
header.append(long: allocatorOffset)
header.append(long: allocatorSize)
header.append(long: allocatorOffset)
for value: UInt32 in [0x0000_100C, 0x0000_0087, 0x0000_200B, 0] {
    header.append(long: value)
}

// Offsets are counted from after the first four bytes.
var file = Data()
file.append(long: 1)
file.append(header.padded(to: 0x20))
file.append(tree.padded(to: Int(allocatorOffset) - 0x20))
file.append(allocator.padded(to: Int(allocatorSize)))
file.append(leaf.padded(to: 0x1000))
try file.write(to: volume.appendingPathComponent(".DS_Store"))
