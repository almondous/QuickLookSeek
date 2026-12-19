import AVFoundation
import Cocoa
import ImageIO
import UniformTypeIdentifiers

let pngQueue = DispatchQueue(label: "io.github.almondous.QuickLookSeek.png", qos: .userInitiated)

private func fileURL(_ el: AXUIElement, _ key: String) -> URL? {
  let value: AnyObject? = attr(el, key)
  if let url = value as? URL, url.isFileURL { return url }
  guard let str = value as? String else { return nil }
  if str.hasPrefix("/") { return URL(fileURLWithPath: str) }
  if str.hasPrefix("file:") { return URL(string: str) }
  return nil
}

private func sourceURL(_ ax: AXUIElement, _ win: AXUIElement, _ movie: AXUIElement) -> URL? {
  let parts = children(win)
  let names = parts.filter { attr($0, "AXRole") == "AXStaticText" }.compactMap {
    attr($0, "AXValue") as String?
  }
  func matches(_ u: URL) -> Bool {
    names.contains(u.lastPathComponent)
      || names.contains(u.deletingPathExtension().lastPathComponent)
  }
  for el in [win, movie] + parts {
    for key in ["AXURL", "AXDocument"] {
      if let u = fileURL(el, key), matches(u) { return u }
    }
  }
  // Only inspect selected rows of the foremost Finder window.
  let windows: [AXUIElement] = attr(ax, "AXWindows") ?? []
  guard
    let parent = windows.first(where: {
      !CFEqual(win, $0) && attr($0, "AXSubrole") == "AXStandardWindow"
    })
  else { return nil }
  var found = Set<URL>()
  var budget = 260
  func walk(_ el: AXUIElement, _ depth: Int, _ selected: Bool) {
    guard depth > 0, budget > 0 else { return }
    budget -= 1
    let role: String = attr(el, "AXRole") ?? ""
    if role == "AXToolbar" || attr(el, "AXIdentifier") == "sidebar" { return }
    let chosen = selected || (attr(el, "AXSelected") as Bool? ?? false)
    if chosen, let u = fileURL(el, "AXURL"), matches(u) { found.insert(u.standardizedFileURL) }
    for key in ["AXSelectedRows", "AXSelectedChildren"] {
      if let rows: [AXUIElement] = attr(el, key), !rows.isEmpty {
        for row in rows.prefix(32) { walk(row, depth - 1, true) }
        return
      }
    }
    for sub in children(el).prefix(80) { walk(sub, depth - 1, chosen) }
  }
  walk(parent, 12, false)
  if found.count == 1 { return found.first }
  if found.isEmpty, let folder = fileURL(parent, "AXDocument"), names.count == 1,
    let name = names.first, !name.contains("/"), name != "..", name != ".",
    FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path)
  {
    return folder.appendingPathComponent(name)
  }
  return nil
}

private func feedback(_ message: String, _ ok: Bool) {
  DispatchQueue.main.async {
    status.title = message
    item.button?.title = ok ? "PNG ✓" : "PNG !"
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
      item.button?.title = refs.isEmpty ? "↔15" : "←15→"
    }
  }
}

func captureFrame(_ ax: AXUIElement, _ win: AXUIElement, _ movie: AXUIElement, _ bar: AXUIElement?)
{
  guard let bar, let value: NSNumber = attr(bar, "AXValue"), value.doubleValue.isFinite,
    value.doubleValue >= 0
  else {
    feedback("再生位置を取得できません", false)
    return
  }
  let time = value.doubleValue
  guard let url = sourceURL(ax, win, movie), let current: AXUIElement = attr(ax, "AXFocusedWindow"),
    CFEqual(current, win)
  else {
    feedback("Finderで元動画を特定できません", false)
    return
  }
  pngQueue.async {
    Task {
      do {
        let result = try await writeFrame(url, time)
        feedback("保存済み  " + result.lastPathComponent, true)
      } catch { feedback("PNG保存失敗  " + error.localizedDescription, false) }
    }
  }
}

func writeFrame(_ url: URL, _ time: Double) async throws -> URL {
  let asset = AVURLAsset(url: url)
  let duration = try await asset.load(.duration).seconds
  guard duration.isFinite, duration > 0 else { throw CocoaError(.fileReadCorruptFile) }
  let generator = AVAssetImageGenerator(asset: asset)
  generator.appliesPreferredTrackTransform = true
  generator.apertureMode = .encodedPixels
  generator.requestedTimeToleranceBefore = .zero
  generator.requestedTimeToleranceAfter = .zero
  // AX reports the timeline position rounded to the width of the scrubber.
  // For constant-rate material choose the nearest presentation timestamp.
  var nearest = time
  if let track = try await asset.loadTracks(withMediaType: .video).first {
    let frame = try await track.load(.minFrameDuration)
    let fps = try await track.load(.nominalFrameRate)
    if frame.seconds.isFinite, frame.seconds > 0, abs(Double(fps) * frame.seconds - 1) < 0.001 {
      nearest = (time / frame.seconds).rounded() * frame.seconds
    }
  }
  let request = CMTime(seconds: min(nearest, max(0, duration - 0.001)), preferredTimescale: 60000)
  let (image, actual) = try await generator.image(at: request)
  let bytes = NSMutableData()
  guard
    let encoder = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil)
  else { throw CocoaError(.fileWriteUnknown) }
  CGImageDestinationAddImage(encoder, image, nil)
  guard CGImageDestinationFinalize(encoder) else { throw CocoaError(.fileWriteUnknown) }
  let sec = Int(max(0, actual.seconds))
  var base = url.deletingPathExtension().lastPathComponent
  while base.utf8.count > 220 { base.removeLast() }
  let stem = base + String(format: "_%02d-%02d-%02d", sec / 3600, sec / 60 % 60, sec % 60)
  for i in 1...9999 {
    let dest = url.deletingLastPathComponent().appendingPathComponent(
      stem + (i == 1 ? "" : "_\(i)") + ".png")
    do {
      try (bytes as Data).write(to: dest, options: .withoutOverwriting)
      return dest
    } catch let err as CocoaError where err.code == .fileWriteFileExists { continue }
  }
  throw CocoaError(.fileWriteFileExists)
}
