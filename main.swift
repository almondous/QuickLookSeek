import Carbon
import Cocoa

struct ArrowPair {
  var previous: (Double, Double)?
  mutating func movement(_ step: Double, at time: Double) -> Double {
    if let (prior, stamp) = previous, prior == step, time >= stamp, time <= stamp + 0.300 {
      previous = nil
      return step * 3
    }
    previous = (step, time)
    return step
  }
}
var pair = ArrowPair()
func halfway(_ position: Double, _ end: Double, forward: Bool) -> Double {
  let t = max(0, min(position, end))
  return forward ? t + (end - t) / 2 : t / 2
}
func destination(_ t: Double, _ delta: Double, _ end: Double) -> Double {
  min(end, max(0, t + delta))
}
if CommandLine.arguments.contains("--self-test") {
  for (start, delta, end, expected) in [
    (33.0, 15.0, 65.0, 48.0), (46, -15, 65, 31), (5, -15, 65, 0), (60, 15, 65, 65), (0, 15, 8, 8),
    (30.25, 15, 100, 45.25),
  ] {
    precondition(destination(start, delta, end) == expected)
  }
  print("PASS: 6 seek calculations")
  for direction in [15.0, -15.0] {
    for interval in [0.05, 0.299, 0.300, 0.300001, 0.45] {
      var test = ArrowPair()
      let first = test.movement(direction, at: 100)
      let next = test.movement(direction, at: 100 + interval)
      precondition(first == direction && first + next == (interval <= 0.300 ? 4 : 2) * direction)
    }
    var test = ArrowPair()
    let actual = [direction, -direction, -direction, -direction, -direction].enumerated().map {
      test.movement($0.element, at: Double($0.offset) / 10)
    }
    precondition(actual == [direction, -direction, -direction * 3, -direction, -direction * 3])
  }
  print("PASS: arrow pairs in both directions, 300ms inclusive, timeout, reversal, pair reset")
  for (t, end, right, left) in [
    (300.0, 600.0, 450.0, 150.0), (450, 600, 525, 225), (150, 600, 375, 75), (0, 600, 300, 0),
    (600, 600, 600, 300), (0.25, 1, 0.625, 0.125),
  ] {
    precondition(halfway(t, end, forward: true) == right && halfway(t, end, forward: false) == left)
  }
  print("PASS: 12 half-distance checks")
  exit(0)
}
let app = NSApplication.shared
let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
let status = NSMenuItem(title: "待機中", action: nil, keyEquivalent: "")
func report(_ message: String) {
  DispatchQueue.main.async { status.title = message }
}
func attr<T>(_ el: AXUIElement, _ name: String) -> T? {
  var v: CFTypeRef?
  guard AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success else { return nil }
  return v as? T
}
func children(_ el: AXUIElement) -> [AXUIElement] { attr(el, "AXChildren") ?? [] }
let playback = DispatchQueue(
  label: "io.github.almondous.QuickLookSeek.playback", qos: .userInitiated)
var pointerGeneration = 0
var revealOrigin: CGPoint?
var revealPoint: CGPoint?
func restorePointer() {
  if let old = revealOrigin, let last = revealPoint, let now = CGEvent(source: nil)?.location,
    hypot(now.x - last.x, now.y - last.y) < 3
  {
    CGEvent(
      mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: old, mouseButton: .left)?
      .post(tap: .cghidEventTap)
  }
  revealOrigin = nil
  revealPoint = nil
}
// The volume control may precede the nested playback timeline.
func timeline(in controls: [AXUIElement]) -> AXUIElement? {
  let sliders = controls.filter { attr($0, "AXRole") == "AXSlider" }
  let candidates = sliders.filter { el in
    let name = ["AXDescription", "AXIdentifier", "AXTitle", "AXHelp"].compactMap {
      attr(el, $0) as String?
    }.joined(separator: " ").lowercased()
    guard !name.contains("volume"), !name.contains("音量"),
      let upper: NSNumber = attr(el, "AXMaxValue"), upper.doubleValue > 1
    else { return false }
    return name.contains("timeline") || name.contains("タイムライン") || name.contains("再生位置")
      || name.contains("scrub")
  }
  if candidates.count == 1 { return candidates[0] }
  // Unlabelled timeline on some AVKit versions. Never write to a 0...1 slider.
  let timed = sliders.filter { el in
    guard let upper: NSNumber = attr(el, "AXMaxValue"), upper.doubleValue > 1 else { return false }
    let label = (attr(el, "AXDescription") as String? ?? "").lowercased()
    return !label.contains("volume") && !label.contains("音量") && !label.contains("zoom")
      && !label.contains("ズーム")
  }
  return timed.count == 1 ? timed[0] : nil
}
func reveal() {
  guard revealOrigin == nil, let finder = NSWorkspace.shared.frontmostApplication,
    finder.bundleIdentifier == "com.apple.finder",
    let win: AXUIElement = attr(
      AXUIElementCreateApplication(finder.processIdentifier), "AXFocusedWindow"),
    children(win).contains(where: {
      (attr($0, "AXIdentifier") as String? ?? "").hasPrefix("QLControl")
    }),
    let view = children(win).first(where: { attr($0, "AXRole") == "AXImage" }),
    let pos: AXValue = attr(view, "AXPosition"), let size: AXValue = attr(view, "AXSize")
  else { return }
  var p = CGPoint.zero
  var sz = CGSize.zero
  guard AXValueGetValue(pos, .cgPoint, &p), AXValueGetValue(size, .cgSize, &sz), sz.height > 60
  else { return }
  revealOrigin = CGEvent(source: nil)?.location
  let point = CGPoint(x: p.x + sz.width / 2, y: p.y + sz.height - 25)
  revealPoint = point
  CGEvent(
    mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)?
    .post(tap: .cghidEventTap)
}
func playbackChildren(_ root: AXUIElement, _ depth: Int = 3) -> [AXUIElement] {
  let direct = children(root)
  if depth == 0 { return direct }
  return direct
    + direct.filter { attr($0, "AXRole") == "AXGroup" }.flatMap { playbackChildren($0, depth - 1) }
}
func seek(_ delta: Double, half: Bool) {
  pointerGeneration += 1
  let generation = pointerGeneration
  defer {
    playback.asyncAfter(deadline: .now() + 0.45) {
      if generation == pointerGeneration { restorePointer() }
    }
  }
  guard AXIsProcessTrusted() else {
    report("アクセシビリティ権限が必要です")
    return
  }
  guard let finder = NSWorkspace.shared.frontmostApplication,
    finder.bundleIdentifier == "com.apple.finder"
  else {
    report("Finderが前面にありません")
    return
  }
  let ax = AXUIElementCreateApplication(finder.processIdentifier)
  AXUIElementSetMessagingTimeout(ax, 0.4)
  guard let win: AXUIElement = attr(ax, "AXFocusedWindow") else {
    report("no focused window")
    return
  }
  let parts = children(win)
  let ids = parts.compactMap { attr($0, "AXIdentifier") as String? }
  let roles = parts.compactMap { attr($0, "AXRole") as String? }
  guard ids.contains(where: { $0.hasPrefix("QLControl") }),
    let movie = parts.first(where: { attr($0, "AXRole") == "AXImage" })
  else {
    report("Quick Look未検出 " + roles.prefix(5).joined(separator: ","))
    return
  }
  func controls() -> [AXUIElement] {
    guard let current: AXUIElement = attr(ax, "AXFocusedWindow"), CFEqual(win, current),
      let view = children(current).first(where: { attr($0, "AXRole") == "AXImage" })
    else { return [] }
    return playbackChildren(view)
  }
  func slider() -> AXUIElement? { timeline(in: controls()) }
  if revealOrigin == nil { revealOrigin = CGEvent(source: nil)?.location }
  func move(_ pt: CGPoint) {
    CGEvent(
      mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: pt, mouseButton: .left)?
      .post(tap: .cghidEventTap)
  }

  let hidden = slider() == nil
  if hidden {
    guard let pos: AXValue = attr(movie, "AXPosition"), let size: AXValue = attr(movie, "AXSize")
    else {
      report("no bounds")
      return
    }
    var p = CGPoint.zero
    var sz = CGSize.zero
    guard AXValueGetValue(pos, .cgPoint, &p), AXValueGetValue(size, .cgSize, &sz), sz.height > 60
    else { return }
    for i in 0..<24 {
      if !finder.isActive { return }
      if i < 4 || i == 9 {
        let point = CGPoint(x: p.x + sz.width / 2 + CGFloat(i * 5), y: p.y + sz.height - 65)
        move(point)
        revealPoint = point
      }
      usleep(45000)
      if slider() != nil { break }
    }
  }
  guard finder.isActive else {
    report("Finder inactive")
    return
  }
  let elements = controls()
  let bar = slider()
  if delta == 0 {
    captureFrame(ax, win, movie, bar)
    return
  }
  func seconds() -> Double? {
    if let b = slider(), let v: AnyObject = attr(b, "AXValue") {
      if let n = v as? NSNumber { return n.doubleValue }
      if let n = Double(String(describing: v)) { return n }
    }
    for el in controls() where attr(el, "AXRole") == "AXStaticText" {
      if let str: String = attr(el, "AXValue"), str.contains(":") {
        let fields = str.split(separator: ":").compactMap { Double($0) }
        if fields.count >= 2 { return fields.reduce(0) { $0 * 60 + $1 } }
      }
    }
    return nil
  }
  let t = seconds() ?? -1
  let labels = elements.map { e in
    ["AXTitle", "AXDescription", "AXHelp", "AXIdentifier"].compactMap { attr(e, $0) as String? }
      .joined(separator: " ").lowercased()
  }
  let button = labels.firstIndex(where: { label in
    label.contains("15")
      && (delta > 0
        ? (label.contains("forward") || label.contains("進"))
        : (label.contains("back") || label.contains("戻")))
  })
  var result = AXError.failure
  var method = "button"
  var target = max(0, t + delta)
  if half {
    guard let bar, let value: NSNumber = attr(bar, "AXValue"),
      let maxValue: NSNumber = attr(bar, "AXMaxValue"), maxValue.doubleValue.isFinite,
      maxValue.doubleValue > 0, value.doubleValue.isFinite, finder.isActive
    else {
      report("再生位置または長さを取得できません")
      return
    }
    let goal = halfway(value.doubleValue, maxValue.doubleValue, forward: delta > 0)
    let change = AXUIElementSetAttributeValue(bar, "AXValue" as CFString, NSNumber(value: goal))
    usleep(240000)
    let actual = seconds() ?? -1
    report(
      String(
        format: "half %.3f / %.3f → %.3f (目標 %.3f) AX %d", value.doubleValue, maxValue.doubleValue,
        actual, goal, change.rawValue))
    return
  }
  if let i = button {
    for n in 0..<Int(abs(delta) / 15) {
      if n > 0 { usleep(90000) }
      guard finder.isActive, let current: AXUIElement = attr(ax, "AXFocusedWindow"),
        CFEqual(win, current)
      else { return }
      result = AXUIElementPerformAction(elements[i], "AXPress" as CFString)
      if result != .success { break }
    }
  }
  if result == .success, t >= 0 {
    usleep(230000)
    if let after = seconds(), abs(target - t) > 2,
      abs(target - after) > 3 && abs(after - t) < abs(delta) - 3, finder.isActive, slider() != nil
    {
      result = .failure
    }
  }
  if result != .success, let bar, t >= 0, finder.isActive {
    method = "slider"
    if let end: NSNumber = attr(bar, "AXMaxValue"), end.doubleValue > 0 {
      target = destination(t, delta, end.doubleValue)
    }
    result = AXUIElementSetAttributeValue(bar, "AXValue" as CFString, NSNumber(value: target))
  }
  if result != .success {
    report("AX error \(result.rawValue) controls=\(elements.count) t=\(t)")
    return
  }
  usleep(70000)
  let actual = seconds() ?? -1
  guard t >= 0, actual >= 0 else {
    report("15秒ボタン操作済み・位置不明")
    return
  }
  report(
    String(format: "\(method) %.2f → %.2f (目標 %.2f) AX %d", t, actual, target, result.rawValue))

}
let mappings: [(key: Int, symbol: String, seconds: Double, half: Bool)] = [
  (kVK_LeftArrow, "←", -15, false), (kVK_RightArrow, "→", 15, false),
  (kVK_ANSI_C, "C", 0, false),
  (kVK_LeftArrow, "⇧←", -15, true), (kVK_RightArrow, "⇧→", 15, true),
]
var refs = [EventHotKeyRef]()
func unregister() {
  if !refs.isEmpty { playback.async { restorePointer() } }
  for ref in refs { UnregisterEventHotKey(ref) }
  if !refs.isEmpty {
    report("待機中")
    item.button?.title = "↔15"
  }
  pair = ArrowPair()
  held.removeAll()
  refs.removeAll()
}
var held = Set<UInt32>()
var specs = [kEventHotKeyPressed, kEventHotKeyReleased].map {
  EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
}
let installed = InstallEventHandler(
  GetApplicationEventTarget(),
  { _, event, _ in
    var id = EventHotKeyID()
    guard
      GetEventParameter(
        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
        MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
      id.signature == 0x514C_3135
    else { return OSStatus(eventNotHandledErr) }
    let code = id.id
    if GetEventKind(event) == UInt32(kEventHotKeyReleased) {
      held.remove(code)
      return noErr
    }
    guard held.insert(code).inserted else { return noErr }
    guard code > 0, code <= mappings.count else { return noErr }
    let binding = mappings[Int(code) - 1]
    // Use the original key-down timestamp even if Quick Look was busy.
    let stamp = GetEventTime(event)
    if binding.half || binding.seconds == 0 { pair = ArrowPair() }
    let delta =
      (binding.half || binding.seconds == 0)
      ? binding.seconds : pair.movement(binding.seconds, at: stamp)
    playback.async {
      if delta != 0 { reveal() }
      seek(delta, half: binding.half)
    }
    return noErr
  }, 2, &specs, nil, nil)
func update() {
  guard let finder = NSWorkspace.shared.frontmostApplication,
    finder.bundleIdentifier == "com.apple.finder", AXIsProcessTrusted()
  else {
    unregister()
    return
  }
  let ax = AXUIElementCreateApplication(finder.processIdentifier)
  AXUIElementSetMessagingTimeout(ax, 0.25)
  guard let win: AXUIElement = attr(ax, "AXFocusedWindow") else {
    unregister()
    return
  }
  let parts = children(win)
  guard
    parts.contains(where: { (attr($0, "AXIdentifier") as String? ?? "").hasPrefix("QLControl") }),
    parts.contains(where: { attr($0, "AXRole") == "AXImage" })
  else {
    unregister()
    return
  }
  guard refs.isEmpty else { return }
  for (i, binding) in mappings.enumerated() {
    var ref: EventHotKeyRef?
    let result = RegisterEventHotKey(
      UInt32(binding.key), binding.half ? UInt32(shiftKey) : 0,
      EventHotKeyID(signature: 0x514C_3135, id: UInt32(i + 1)), GetApplicationEventTarget(), 0, &ref
    )
    guard result == noErr, let ref else {
      unregister()
      report("キー登録エラー \(result)")
      return
    }
    refs.append(ref)
  }
  item.button?.title = "←15→"
  report("Quick Look ← → ⇧← ⇧→ C 登録済み")
}
app.setActivationPolicy(.accessory)
item.button?.title = "↔15"
let menu = NSMenu()
menu.addItem(status)
menu.addItem(withTitle: "←  15秒戻る     →  15秒進む", action: nil, keyEquivalent: "")
menu.addItem(withTitle: "0.3秒以内に同じ矢印を2回で合計60秒", action: nil, keyEquivalent: "")
menu.addItem(withTitle: "⇧←  先頭までの半分戻る     ⇧→  残りの半分進む", action: nil, keyEquivalent: "")
menu.addItem(withTitle: "C  現在のフレームを動画と同じ場所にPNG保存", action: nil, keyEquivalent: "")
menu.addItem(
  withTitle: "QuickLookSeekを終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
item.menu = menu
if !AXIsProcessTrusted() { report("アクセシビリティ権限が必要です") }
update()
let observer = NSWorkspace.shared.notificationCenter.addObserver(
  forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
) { _ in update() }
let timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in update() }
app.run()
