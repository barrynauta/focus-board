// Focus Board plugin: a picture from your own Photos library, as a card at the top of the Today tab.
//
// Picks, in this order: a photo taken on this day in an earlier year ("6 years ago today"), else one of
// your favourites, else any photo. Screenshots are skipped, wide photos are preferred (the card is a wide
// banner), favourites go first. The pick stays the same all day; Refresh picks another one.
// Nothing leaves your Mac: the photo is read through Apple's Photos framework (macOS asks once whether Focus
// Board may). Two copies are kept in $FOCUSBOARD_CACHE for a week: 1200 px for the card, and 2560 px that a
// click on the card opens (in Preview, or whatever opens JPEG files), to see the whole photo.
//
// Options (config.json "options"):
//   album: only photos from the album with this name
//   pick:  "on-this-day" (default: this day, else favourites, else any), "favourites" or "any"
import AppKit
import Photos

let env = ProcessInfo.processInfo.environment
let cache = URL(fileURLWithPath: env["FOCUSBOARD_CACHE"] ?? NSTemporaryDirectory() + "focusboard-photos")
let force = env["FOCUSBOARD_FORCE"] != nil
let albumName = env["FOCUSBOARD_OPTION_ALBUM"]
let pick = env["FOCUSBOARD_OPTION_PICK"] ?? "on-this-day"
let cal = Calendar.current
let today = cal.startOfDay(for: Date())
let stamp = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: today) }()
let cardFile = cache.appendingPathComponent("card-\(stamp).json")

func fail(_ s: String) -> Never { FileHandle.standardError.write((s + "\n").data(using: .utf8)!); exit(1) }

try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
if !force, let d = try? Data(contentsOf: cardFile), !d.isEmpty { FileHandle.standardOutput.write(d); exit(0) }

// access: macOS asks the first time
var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
if status == .notDetermined {
    let done = DispatchSemaphore(value: 0)
    PHPhotoLibrary.requestAuthorization(for: .readWrite) { status = $0; done.signal() }
    _ = done.wait(timeout: .now() + 55)
}
guard status == .authorized || status == .limited else {
    fail("no access to Photos: allow Focus Board in System Settings > Privacy & Security > Photos")
}

// where to look: the whole library or one album
var album: PHAssetCollection?
if let name = albumName {
    let o = PHFetchOptions()
    o.predicate = NSPredicate(format: "localizedTitle == %@", name)
    album = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: o).firstObject
    if album == nil { fail("no album called \(name)") }
}
func fetch(_ predicate: NSPredicate?) -> [PHAsset] {
    let o = PHFetchOptions()
    o.predicate = NSCompoundPredicate(andPredicateWithSubpredicates:
        [NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)] + (predicate.map { [$0] } ?? []))
    let r = album.map { PHAsset.fetchAssets(in: $0, options: o) } ?? PHAsset.fetchAssets(with: o)
    var out: [PHAsset] = []
    r.enumerateObjects { a, _, _ in if !a.mediaSubtypes.contains(.photoScreenshot) { out.append(a) } }
    return out
}

var found: [PHAsset] = []
if pick == "on-this-day" {
    for y in 1...50 {
        guard let d = cal.date(byAdding: .year, value: -y, to: today) else { continue }
        found += fetch(NSPredicate(format: "creationDate >= %@ AND creationDate < %@", d as NSDate, d.addingTimeInterval(86400) as NSDate))
    }
}
if found.isEmpty && pick != "any" { found = fetch(NSPredicate(format: "favorite == YES")) }
if found.isEmpty { found = fetch(nil) }
guard !found.isEmpty else { fail("no photos found") }

// favourites first, then wide ones; the same pick all day, a random one on Refresh
let favs = found.filter(\.isFavorite)
var pool = favs.isEmpty ? found : favs
let wide = pool.filter { $0.pixelWidth >= $0.pixelHeight }
if !wide.isEmpty { pool = wide }
pool.sort { ($0.creationDate ?? .distantPast) < ($1.creationDate ?? .distantPast) }
let day = Int(today.timeIntervalSince1970 / 86400)
let asset = force ? pool.randomElement()! : pool[(day &* 2654435761 & 0x7fffffff) % pool.count]

// the picture, 1200 px on the long side (downloaded from iCloud if only there)
let o = PHImageRequestOptions()
o.isSynchronous = true
o.deliveryMode = .highQualityFormat
o.resizeMode = .exact
o.isNetworkAccessAllowed = true
func save(_ size: CGFloat, _ prefix: String) throws -> URL {
    var image: NSImage?
    PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: size, height: size),
                                          contentMode: .aspectFit, options: o) { img, _ in image = img }
    guard let image, let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
          let jpg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85]) else { fail("could not load the photo") }
    let url = cache.appendingPathComponent("\(prefix)-\(stamp)\(force ? "-\(Int(Date().timeIntervalSince1970))" : "").jpg")
    try jpg.write(to: url)
    return url
}
let picture = try save(1200, "picture"), full = try save(2560, "full")

// the words: when it was taken, and how long ago
var title = "From your photos", subtitle = "Photos"
if let taken = asset.creationDate {
    let f = DateFormatter(); f.dateStyle = .full; f.timeStyle = .none
    let years = cal.dateComponents([.year], from: cal.startOfDay(for: taken), to: today).year ?? 0
    let sameDay = cal.component(.month, from: taken) == cal.component(.month, from: today)
        && cal.component(.day, from: taken) == cal.component(.day, from: today)
    if sameDay && years > 0 { title = years == 1 ? "A year ago today" : "\(years) years ago today" }
    else if asset.isFavorite { title = "One of your favourites" }
    subtitle = f.string(from: taken) + (albumName.map { " · \($0)" } ?? "")
}
let card: [String: String] = ["title": title, "subtitle": subtitle, "image": picture.path,
                              "link": full.absoluteString]
let data = try JSONSerialization.data(withJSONObject: card)
try data.write(to: cardFile)

// keep a week
let week = Date().addingTimeInterval(-7 * 86400)
for f in (try? FileManager.default.contentsOfDirectory(at: cache, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
where ["picture-", "full-", "card-"].contains(where: { f.lastPathComponent.hasPrefix($0) }) {
    if let m = try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, m < week {
        try? FileManager.default.removeItem(at: f)
    }
}
FileHandle.standardOutput.write(data)
