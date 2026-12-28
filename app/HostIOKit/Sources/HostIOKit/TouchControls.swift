// SPDX-License-Identifier: GPL-3.0-or-later
/// A point in the on-screen controls' view, in points, +y down.
public struct TouchPoint: Equatable, Sendable {
    public var x: Double, y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
}

public struct TouchRect: Codable, Equatable, Sendable {
    public var x: Double, y: Double, width: Double, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }

    public var center: TouchPoint { TouchPoint(x: x + width / 2, y: y + height / 2) }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }

    public func contains(_ p: TouchPoint) -> Bool {
        p.x >= x && p.x < x + width && p.y >= y && p.y < y + height
    }
}

public enum TouchBehaviour: String, Codable, CaseIterable, Sendable {
    case hold, toggle, `repeat`
}

/// A Point & click side-bar tool: what the pointer surface does while it is on.
/// Right click, hover and scroll take turns (one on at a time, tapped again for
/// off); the trackpad tool switches tap to click and trackpad apart from them.
public enum PointerTool: String, Codable, CaseIterable, Sendable {
    /// The next press on the surface is the right button; then it is off.
    case rightClick
    /// The finger moves the pointer and presses nothing.
    case hover
    /// A drag turns the wheel.
    case scroll
    /// Tap to click (off) or trackpad (on).
    case trackpad
}

/// One control as the touch state sees it: an id, where it is, and what it does.
public struct TouchTarget: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case button(InputAction, TouchBehaviour)
        /// A stick for `stick` (`.leftStick` or `.rightStick`). A floating
        /// stick starts anywhere in `zone`, which its frame need not be in.
        case stick(PadControl, zone: TouchRect?)
        /// Up, down, left, right.
        case dpad([InputAction])
        /// A stick that presses four actions (up, down, left, right; W S A D in
        /// the Keyboard & mouse layout) as it leans, a diagonal two. It floats in
        /// `zone` as a stick does; it has no thumb button.
        case keyStick([InputAction], zone: TouchRect?)
        /// A look area: a finger dragged on it moves the mouse (`lookScale`
        /// counts a point). It takes what no other control does.
        case look
        /// A pointer surface (Point & click): with tap to click the pointer goes
        /// where the finger is and the left button is down while it is; as a
        /// trackpad a drag moves the pointer and a short tap clicks. The tools
        /// change both. `view` is the rectangle the game's picture fills (the
        /// whole view from a layout; `setPicture` gives the aspect-fitted picture):
        /// a point's place in it is its place in the client area.
        /// It takes what no other control does.
        case pointer(view: TouchRect)
        /// A side-bar tool: a press turns it on or off.
        case tool(PointerTool)
        /// A touch keyboard's key (TouchKeyboard): its VK is held while a finger is on it.
        case key(UInt8)
        /// A touch keyboard's Shift, Ctrl or Alt (its VK): sticky, as TouchControls has it.
        case modifier(UInt8)
    }

    public var id: String
    public var kind: Kind
    public var frame: TouchRect
    /// A mouse button for what a finger last touched (Dismantle): it clicks once as the finger lifts, still on it and
    /// not one of three, and only while the pointer is still on what was touched (`TouchControls.onSpot`).
    public var forSpot: Bool

    public init(id: String, kind: Kind, frame: TouchRect, forSpot: Bool = false) {
        self.id = id; self.kind = kind; self.frame = frame; self.forSpot = forSpot
    }

    /// Where a touch starting at p takes this control.
    func takes(_ p: TouchPoint) -> Bool {
        if let zone { return zone.contains(p) }
        return frame.contains(p)
    }

    /// A floating stick's zone.
    var zone: TouchRect? {
        switch kind {
        case .stick(_, let z), .keyStick(_, let z): z
        default: nil
        }
    }

    var floats: Bool { zone != nil }

    /// The order touches find controls in: fixed controls (0), then floating
    /// sticks' zones (1), then the surfaces under everything (2).
    var layer: Int {
        switch kind {
        case .look, .pointer: 2
        default: floats ? 1 : 0
        }
    }
}

/// What a surface sends once rather than holds: InputMixer passes it on in order.
public enum TouchPointerEvent: Equatable, Sendable {
    /// Relative motion in mouse counts, +y down (the look area, the trackpad).
    case move(dx: Int32, dy: Int32)
    /// The pointer to this place in the client area, 0...65535 each way (tap to click, hover).
    case place(x: Int32, y: Int32)
    /// A button pressed and let go where the pointer is (a trackpad tap).
    case click(MouseAction)
    /// Wheel notches, + toward the top (a finger dragging the content down).
    case wheel(Int)
}

/// What the on-screen controls hold now, for InputMixer.
public struct TouchOutput: Equatable, Sendable {
    /// The pad the controls make (merged into slot 0).
    public var pad = PadInput()
    public var keys: Set<InputAction> = []
    public var mouse: Set<MouseAction> = []
    public var playport: Set<PlayportAction> = []
    /// What happened since the last `takeOutput`, in order (empty in `output`).
    public var events: [TouchPointerEvent] = []
    public init() {}

    mutating func apply(_ a: InputAction) {
        switch a {
        case .pad(let c): pad.press(c)
        case .key: keys.insert(a)
        case .mouse(let m): mouse.insert(m)
        case .playport(let p): playport.insert(p)
        }
    }
}

extension PadInput {
    /// Presses a pad control fully; a stick's deflection is set apart.
    mutating func press(_ c: PadControl) {
        switch c {
        case .a: a = true
        case .b: b = true
        case .x: x = true
        case .y: y = true
        case .lb: leftShoulder = true
        case .rb: rightShoulder = true
        case .lt: leftTrigger = 1
        case .rt: rightTrigger = 1
        case .start: menu = true
        case .back: options = true
        case .ls: leftThumb = true
        case .rs: rightThumb = true
        case .up: up = true
        case .down: down = true
        case .left: left = true
        case .right: right = true
        case .leftStick, .rightStick: break
        }
    }
}

/// Where a finger that lands on the game goes (touch controls 2e, owner
/// 2026-10-13): while the on-screen controls show, only to them (a control, or
/// a floating stick's zone); one outside them is ignored, as a stray touch
/// would flick the view of a mouse-look game. With no controls shown (the
/// layout Off, a controller connected), it is the game's left mouse button.
public enum TouchRoute: Equatable, Sendable {
    case controls
    case ignored
    case game

    public static func decide(controlsShown: Bool, onControl: Bool) -> TouchRoute {
        guard controlsShown else { return .game }
        return onControl ? .controls : .ignored
    }
}

/// The on-screen controls' touch state: which fingers are on which control,
/// and what that holds (PLA-13, phase 1;
/// S1Probe's UI/TouchControlsView.swift feeds it UIKit's touches). Geometry is
/// in the view's points, +y down; a control's frame comes from its layout
/// (PlayportKit ControlLayout).
///
/// - A button does its action while it is held (`hold`), flips it on each
///   press (`toggle`), or presses it again and again while held (`repeat`,
///   on for the first half of each `repeatInterval`). Two fingers on one
///   button hold it until the last lifts.
/// - A stick starts where the thumb lands: the deflection is the finger's
///   distance from there over the stick's radius, clamped to the unit circle
///   (+y up, as XInput has it). A floating stick starts anywhere in its zone
///   (the Gamepad layout's lower corners, one for each stick); a control that
///   overlaps a zone is hit first. A second touch within `doubleTapWindow` of a short tap on the same
///   stick holds its thumb button (L3, R3) as long as it is down.
/// - A d-pad holds the one or two directions the finger is toward from its
///   centre (8 ways), none inside `dpadDeadZone` of its half size.
/// - `cancelled` takes a finger back as if it had never come down: a toggle it
///   flipped flips back, and it counts as no tap (the three-finger tap that
///   opens the in-game menu takes its fingers back from the controls).
/// - `releaseAll` lets go of everything, toggles too: the in-game menu, the
///   app leaving the front, a layout change, the controls hiding.
///
/// Phase 4 (the Keyboard & mouse and Point & click layouts):
///
/// - A key stick (W A S D) floats like a stick; each axis apart presses its
///   direction from `keyStickPressAt` of the radius until it falls under
///   `keyStickReleaseAt` (hysteresis), a diagonal two. Over a tap-to-click pointer
///   surface, a tap on it that never became a drag (`tapTime`, `tapSlop`) is the
///   surface's: a click where it landed, so a menu under the stick works. Not while
///   another finger points: the aim stays that finger's.
/// - A look area is under every other control: a finger dragged on it moves
///   the mouse `lookScale` counts a point; several fingers each move it.
/// - A pointer surface is under every other control, and only the first finger
///   on it points (another does nothing). With tap to click (`trackpad` off)
///   the pointer goes where the finger lands (`place`) and follows it, with the
///   left button down until it lifts, and `magnifier` is the point under it.
///   As a trackpad a drag moves the pointer `trackpadScale` counts a point and
///   a tap (up within `tapTime`, never `tapSlop` from where it landed) clicks.
/// - With `aimAhead` set, a finger on the surface moves the pointer and holds no button,
///   so a hold shows what is under it and picks nothing. A tap (`pickTime`, `tapSlop`;
///   one in a key stick's zone too) presses the button where it was as it lifts, for
///   `pressTime`. In the picture's bottom strip, under a character that only aims up,
///   the pointer goes up the picture above the finger instead. In a fight (`inPlay`, or a key stick steers) the
///   whole lower half does: the aim is up from the middle of the field, and flat at its sides or after a slide
///   sideways (`placeFromBelow`). A flick up or down (up within
///   `pickTime`, still moving) turns the wheel a notch a tick, so it scrolls a menu's list; a
///   slower drag is an aim and turns nothing. Two fingers turn it as they go, dragged or pinched,
///   and leave the pointer. Neither while a key stick steers, which is play.
/// - With `harvestButton` set too, a tap on it and then one beside its column start a harvest: from
///   then a finger held still for `pickTime` holds the right button, until a tap on `harvestDone` or in that column.
///   Nothing else does, as that button may destroy elsewhere. An aim dragged first stays: the launch's tap leaves it.
/// - The tools (PointerTool): with right click on, the next press (or trackpad
///   tap) is the right button, then the tool is off; hover places the pointer
///   (or moves it) and presses nothing; scroll places it where the finger lands
///   and turns the wheel a notch each `scrollStep` points dragged, the content
///   following the finger. The trackpad tool flips `trackpad`.
/// - A cancelled finger on the surface clicks nothing (right click stays on);
///   a cancelled tool press flips the tool back. `releaseAll` lets go of the
///   button and turns the tools off; `trackpad` is kept, a preference.
/// - Motion, places, trackpad clicks and wheel notches are events, handed
///   over once by `takeOutput` (InputMixer sends them before the holds' edges);
///   `output` has the holds alone.
///
/// The touch keyboard (TouchKeyboard; phase 4 item 2):
///
/// - A key holds its VK while a finger is on it.
/// - Shift, Ctrl and Alt are sticky (`sticky`): a tap holds one down until the
///   next key goes up (latched); a second tap within `doubleTapWindow` keeps it
///   down until it is tapped again (locked); a later tap on a latched one lets
///   go. Held under a finger while another key is pressed, it is a chord and
///   goes up with the finger. A cancelled tap leaves it as it was;
///   `releaseAll` lets go of them all.
public struct TouchControls: Sendable {
    /// A sticky modifier that stays down with no finger on it.
    public enum Sticky: Equatable, Sendable {
        /// Until the next key goes up.
        case latched
        /// Until it is tapped again.
        case locked
    }

    public var doubleTapWindow = 0.3
    public var repeatInterval = 0.1
    public var dpadDeadZone = 0.25
    /// A look area's mouse counts for each point a finger moves.
    public var lookScale = 3.0
    /// A key stick holds a direction from this lean (of its radius)...
    public var keyStickPressAt = 0.5
    /// ...until it falls under this one, so a lean at the threshold does not flicker.
    public var keyStickReleaseAt = 0.4
    /// A trackpad's mouse counts for each point a finger moves.
    public var trackpadScale = 2.0
    /// The points a scroll drag goes for one wheel notch.
    public var scrollStep = 20.0
    /// A trackpad tap: up within this many seconds...
    public var tapTime = 0.25
    /// ...never this many points from where it landed.
    public var tapSlop = 10.0
    /// How far down the picture (0...1) the strip starts where a finger aims ahead of itself; nil: a finger is the button.
    public var aimAhead: Double?
    /// The part of the picture's height over which the pointer goes from the finger up to the middle.
    public var aheadRamp = 0.04
    /// The picture shows a fight (the game's own crosshair is where the pointer is, CrosshairMark). With `aimAhead`, a
    /// finger in the lower half then aims from below; elsewhere it must stay on what it shows.
    public var inPlay = false {
        didSet {
            guard inPlay != oldValue else { return }
            if inPlay { harvest = .off }   // a harvest has no crosshair
            guard !inPlay, !steering, slideFrom != nil else { return }
            slideFrom = nil
            placeDue = true   // the finger may be on a card that just came
        }
    }
    /// A slide this many points sideways turns an aim from below from up to flat.
    public var slideReach = 110.0
    /// Where the pointer was last placed, in parts of the picture, and when.
    public private(set) var placed: (x: Double, y: Double, time: Double)?
    /// With `aimAhead`, a tap that picks is up within this many seconds; longer, it was a look or an aim.
    public var pickTime = 0.35
    /// The menu button that starts a harvest, in parts of the picture (0...1); nil: a hold never presses.
    public var harvestButton: TouchRect?
    /// Where the button that closes a harvest's result may be, in parts of the picture: a tap there ends the harvest.
    public var harvestDone: TouchRect?
    /// The picture shows the base (SceneMark): no harvest runs there, and its right button dismantles, so a hold never presses it.
    public var inBase = false {
        didSet {
            guard inBase != oldValue else { return }
            onSpot = false
            guard inBase else { return }
            if harvest == .running { harvest = .off }
            for (n, f) in fingers where f.points && f.button == .right { fingers[n]?.button = nil }
        }
    }
    /// The pointer is where a finger last touched, and the picture has not moved under it since. `forSpot` buttons need it.
    public private(set) var onSpot = false
    /// A hold that speeds a harvest up stays this near where it landed: a thumb rolls, a drag goes further.
    public var holdSlop = 20.0
    /// Two fingers landing within this many seconds are one gesture; later, the second is the next touch.
    public var pairTime = 0.1
    /// A flick goes this far up or down...
    public var flickTravel = 40.0
    /// ...and scrolls this many times as far.
    public var flickGain = 2.0
    /// ...if it lifts within this many seconds of moving.
    public var flickRest = 0.1
    /// How long its press lasts: a few of the game's frames, so none misses it.
    public var pressTime = 0.05
    /// The pointer surface is a trackpad (else tap to click).
    public var trackpad = false
    /// The tool on now: right click, hover or scroll (the trackpad is `trackpad`).
    public private(set) var tool: PointerTool?
    /// The touch keyboard's modifiers down with no finger on them, by target id.
    public private(set) var sticky: [String: Sticky] = [:]

    public private(set) var targets: [TouchTarget]
    /// The controls not shown now: no touch finds them. A finger already on one keeps it.
    public var hidden: Set<String> = []

    private struct Finger: Sendable {
        var target: Int
        var origin: TouchPoint
        var at: TouchPoint
        var began: Double
        var thumb = false
        /// A key stick's directions held now (0 up, 1 down, 2 left, 3 right).
        var keys: Set<Int> = []
        /// The pointer surface's finger that points (the first on it).
        var points = false
        /// The button a tap-to-click finger holds.
        var button: MouseAction?
        /// The farthest it has gone from where it landed.
        var travel = 0.0
        /// When it last moved by more than a resting finger's wobble, and to where.
        var movedAt = -Double.infinity
        var movedTo: TouchPoint
        /// It scrolls or zooms with another finger: it neither points, picks nor flicks.
        var paired = false
        /// Where it was when another finger landed beside it: a gesture's travel counts from there.
        var pairFrom: TouchPoint
        /// Its gesture is over and the other finger gone: it does nothing until it lifts.
        var spent = false
        /// Three fingers were down at once, the menu's tap: it picks nothing.
        var crowd = false
        /// The tool and mode a press on a tool found, for `cancelled`.
        var before: (tool: PointerTool?, trackpad: Bool)?
        /// A modifier's state when the finger came down, for `cancelled`.
        var stickyBefore: Sticky?
        /// Another key was pressed while this modifier's finger was down (a chord).
        var chord = false
    }

    private var fingers: [Int: Finger] = [:]
    private var order: [Int] = []          // fingers in the order they went down
    private var toggled: Set<String> = []
    /// The last short tap on each stick: when it ended.
    private var lastTap: [String: Double] = [:]
    /// When each latched modifier was tapped (a second tap within doubleTapWindow locks it).
    private var latchedAt: [String: Double] = [:]
    private var now = 0.0
    /// The events `takeOutput` hands over next.
    private var events: [TouchPointerEvent] = []
    /// When a pick's press (`aimAhead`) ends: infinity until the first tick, as a lift may be told late.
    private var pressEnd: Double?
    /// What a press until `pressEnd` holds.
    private var pressing = InputAction.mouse(.left)
    /// The pointing finger's place waits for the press to end: moved under it, a click is a drag.
    private var placeDue = false
    /// Where the slide of the finger that aims from below counts from, in the picture's points; nil: it aims where it is.
    private var slideFrom: Double?
    /// A tap in a fight took the pointer from this aim: it goes back once the press is over.
    private var aimBack: (x: Double, y: Double)?
    /// Where a harvest is, as the taps tell it.
    private enum Harvest: Sendable { case off, aiming, aimed, running }
    private var harvest = Harvest.off
    /// A scroll drag's points not yet a notch, two fingers' together.
    private var scrolled = 0.0
    /// The wheel notches a flick has yet to turn.
    private var fling = 0
    /// The relative motion's parts under a count, carried to the next move.
    private var motion = RelativeMotion()

    public init(targets: [TouchTarget] = []) { self.targets = targets }

    /// A new layout, or the same one at a new size: everything held is let go.
    public mutating func setTargets(_ t: [TouchTarget]) {
        releaseAll()
        targets = t
    }

    /// Where the game's picture is in the view (the swap chain aspect-fitted, as
    /// GameSurfaceView routes a game touch): the pointer surface places the
    /// pointer through it. Nothing is let go; a finger down maps to it from its next move.
    public mutating func setPicture(_ picture: TouchRect) {
        for i in targets.indices {
            if case .pointer = targets[i].kind { targets[i].kind = .pointer(view: picture) }
        }
    }

    /// The control a touch at p would take: fixed controls first, then floating
    /// sticks' zones, then the surfaces under everything (a look area).
    public func target(at p: TouchPoint) -> Int? {
        for layer in 0...2 {
            if let i = targets.indices.first(where: { targets[$0].layer == layer && !hidden.contains(targets[$0].id) && targets[$0].takes(p) }) { return i }
        }
        return nil
    }

    /// A finger went down; false when it is on no control (it is the game's).
    @discardableResult
    public mutating func began(_ touch: Int, at p: TouchPoint, time t: Double) -> Bool {
        now = max(now, t)
        guard fingers[touch] == nil, let i = target(at: p) else { return false }
        var f = Finger(target: i, origin: p, at: p, began: t, movedTo: p, pairFrom: p)
        let id = targets[i].id
        switch targets[i].kind {
        case .button(.key(0x1B, _), _):
            harvest = .off   // Esc cancels it
        case .button(_, .toggle):
            if toggled.contains(id) { toggled.remove(id) } else { toggled.insert(id) }
        case .stick:
            if let last = lastTap[id], t - last <= doubleTapWindow { f.thumb = true }
            lastTap[id] = nil
        case .pointer(let view):
            fling = 0
            let first = fingers.first { $0.value.points }
            if aimAhead != nil || first == nil { scrolled = 0 }
            for (n, g) in fingers where g.target == i { fingers[n]?.pairFrom = g.at }
            if let first {
                if aimAhead != nil, !steering, t - first.value.began <= pairTime {
                    fingers[first.key]?.paired = true
                    f.paired = true
                }
                break
            }
            // A new absolute click in a letterbox bar must not hit an edge button.
            // Relative trackpad gestures and drags already in progress still work.
            guard trackpad || view.contains(p) else { return false }
            f.points = true
            slideFrom = nil
            aimBack = nil
            if !trackpad {
                f.button = switch tool {
                case nil: aimAhead == nil ? .left : nil
                case .rightClick: .right
                default: nil
                }
                if pressEnd != nil {
                    placeDue = true
                } else if harvest != .aimed || inBase {
                    place(p, in: view, ahead: f.button == nil)
                }
            }
        case .tool(let x):
            f.before = (tool, trackpad)
            if x == .trackpad { trackpad.toggle() } else { tool = tool == x ? nil : x }
        case .modifier:
            f.stickyBefore = sticky[id]
            switch sticky[id] {
            case nil:
                sticky[id] = .latched
                latchedAt[id] = t
            case .latched?:
                sticky[id] = t - (latchedAt[id] ?? -.infinity) <= doubleTapWindow ? .locked : nil
            case .locked?:
                sticky[id] = nil
            }
        case .key:
            // A modifier under a finger now makes a chord with this key.
            for (n, g) in fingers { if case .modifier = targets[g.target].kind { fingers[n]?.chord = true } }
        default:
            break
        }
        fingers[touch] = f
        order.append(touch)
        if order.count > 2 { for n in order { fingers[n]?.crowd = true } }
        return true
    }

    public mutating func moved(_ touch: Int, at p: TouchPoint, time t: Double) {
        now = max(now, t)
        guard var f = fingers[touch] else { return }
        let from = f.at
        f.at = p
        f.travel = max(f.travel, Self.distance(f.origin, p))
        if Self.distance(f.movedTo, p) >= 2 { f.movedAt = t; f.movedTo = p }
        switch targets[f.target].kind {
        case .look:
            move(dx: (p.x - from.x) * lookScale, dy: (p.y - from.y) * lookScale)
        case .keyStick:
            // Each axis apart, +y up: up, down, left, right.
            let d = deflection(f)
            for (i, lean) in [d.y, -d.y, -d.x, d.x].enumerated() {
                if lean >= keyStickPressAt || (f.keys.contains(i) && lean >= keyStickReleaseAt) { f.keys.insert(i) } else { f.keys.remove(i) }
            }
            if !f.keys.isEmpty { onSpot = false }
        case .pointer where aimAhead != nil && tool == nil && !trackpad && !steering && beside(touch) != nil:
            guard let (id, other) = beside(touch) else { break }
            let turned = scroll(by: Self.distance(p, other) - Self.distance(from, other) + (p.y - from.y) / 2)
            if turned || Self.distance(f.pairFrom, p) >= tapSlop {
                f.paired = true
                fingers[id]?.paired = true
            }
        case .pointer(let view) where f.points && !f.paired:
            if tool == .scroll {
                scroll(by: p.y - from.y)
            } else if trackpad {
                move(dx: (p.x - from.x) * trackpadScale, dy: (p.y - from.y) * trackpadScale)
            } else if harvest != .aimed || inBase || f.travel >= tapSlop {
                if harvest == .aiming, f.travel >= tapSlop { harvest = .aimed }
                if pressEnd != nil { placeDue = true } else { place(p, in: view, ahead: f.button == nil) }
            }
        default:
            break
        }
        fingers[touch] = f
    }

    /// A thumb leans on a key stick: play, not a menu.
    private var steering: Bool { fingers.values.contains { !$0.keys.isEmpty } }

    /// The other fingers on this one's surface, but for one left over from a gesture.
    private func others(_ touch: Int) -> [Int: Finger] {
        fingers.filter { $0.key != touch && $0.value.target == fingers[touch]?.target && !$0.value.spent }
    }

    /// The finger this one scrolls or zooms with and where it is: the only other one, and neither holds a button.
    private func beside(_ touch: Int) -> (Int, TouchPoint)? {
        let others = others(touch)
        guard others.count == 1, let (id, other) = others.first, other.button == nil,
              let f = fingers[touch], f.button == nil, !f.spent else { return nil }
        return (id, other.at)
    }

    /// A finger of the surface is gone: one its gesture leaves behind is spent, and with `aimAhead` the next
    /// touch, which may land before this one lifts, points from here.
    private mutating func handOver(_ f: Finger, in view: TouchRect) {
        let rest = order.filter { fingers[$0]?.target == f.target }
        if f.paired, rest.count == 1, fingers[rest[0]]?.paired == true { fingers[rest[0]]?.spent = true }
        guard aimAhead != nil, f.points, let next = rest.first(where: { fingers[$0]?.paired == false }),
              let g = fingers[next], view.contains(g.origin) else { return }
        fingers[next]?.points = true
    }

    /// A tap's press: the pointer to p, then the left button until `pressEnd`. It also tells where a harvest is.
    private mutating func pick(_ p: TouchPoint, in view: TouchRect) {
        guard pressEnd == nil else { return }   // two taps lifting within one press are one
        pressEnd = .infinity
        pressing = .mouse(.left)
        guard let b = harvestButton else { return place(p, in: view) }
        let at = TouchPoint(x: (p.x - view.x) / view.width, y: (p.y - view.y) / view.height)
        // The launch goes where the aim was dragged, not where this finger is.
        if harvest != .aimed || inBase || at.x < b.maxX { place(p, in: view) }
        switch harvest {
        case _ where b.contains(at): harvest = .aiming
        case .aiming where at.x >= b.maxX, .aimed where at.x >= b.maxX: harvest = .running
        case .running where at.x >= b.maxX && harvestDone?.contains(at) != true: break
        default: harvest = .off
        }
    }

    /// The wheel's notches for a drag `dy` further down, the part under a notch kept; whether it turned.
    @discardableResult
    private mutating func scroll(by dy: Double) -> Bool {
        scrolled += dy
        let notches = (scrolled / scrollStep).rounded(.towardZero)
        guard notches != 0 else { return false }
        scrolled -= notches * scrollStep
        events.append(.wheel(Int(notches)))
        onSpot = false
        return true
    }

    /// Relative motion in counts (fractions carried): a move event when a whole count is due.
    private mutating func move(dx: Double, dy: Double) {
        if let d = motion.add(dx: dx, dy: dy) { events.append(.move(dx: d.0, dy: d.1)) }
    }

    /// The pointer to p's place in the client area (the picture fills `view`), or above it for a finger in the strip that aims `ahead`.
    private mutating func place(_ p: TouchPoint, in view: TouchRect, ahead: Bool = false) {
        let x = min(max(p.x - view.x, 0), view.width - 0.001)
        var y = min(max(p.y - view.y, 0), view.height - 0.001)
        onSpot = true
        if ahead, placeFromBelow(x, y, in: view) { return }
        if ahead, !inBase, let from = aimAhead, y > view.height * from {
            onSpot = false
            y += (view.height / 2 - y) * min(max((y / view.height - from) / aheadRamp, 0), 1)
        }
        send(x / view.width, y / view.height)
    }

    /// The pointer to this place in the picture (0...1).
    private mutating func send(_ x: Double, _ y: Double) {
        guard let f = Pointer.clientFraction(x: x, y: y, width: 1, height: 1) else { return }
        placed = (x, y, now)
        events.append(.place(x: f.0, y: f.1))
    }

    /// In a fight a finger in the lower half is often under the character, and the game shoots only up its field: a
    /// pointer there gives a flat shot to whichever side it is on. Playport does not know where the character is, so
    /// the pointer goes above the finger, and out to the side's edge and down as the aim turns flat: at once from a
    /// finger beside the field, part of the way near the field's sides, and by a slide from anywhere.
    private mutating func placeFromBelow(_ x: Double, _ y: Double, in view: TouchRect) -> Bool {
        let line = 0.5, ramp = 0.08       // it starts here, and is whole this much further down
        guard aimAhead != nil, !inBase, harvest == .off, y > view.height * line, inPlay || steering || slideFrom != nil else {
            slideFrom = nil
            return false
        }
        if slideFrom == nil {
            // The field is the picture's middle half; its middle fifth is up.
            let off = x / view.width - 0.5
            slideFrom = x - min(max((abs(off) - 0.1) / 0.15, 0), 1) * slideReach * (off < 0 ? -1 : 1)
        }
        // The start trails the finger, so turning back answers at once.
        let from = min(max(slideFrom ?? x, x - slideReach), x + slideReach)
        slideFrom = from
        let flat = abs(x - from) / slideReach, fx = x / view.width, fy = y / view.height
        let ax = min(max(fx, 0.05), 0.95) * (1 - flat) + (x < from ? 0.05 : 0.95) * flat
        let ay = 0.25 + 0.68 * flat * flat
        let part = min((fy - line) / ramp, 1)
        onSpot = false
        send(fx + (ax - fx) * part, fy + (ay - fy) * part)
        return true
    }

    /// A tap's click where the pointer is: the right button with right click on (then off), none while hovering or scrolling.
    private mutating func click() {
        guard tool != .hover, tool != .scroll else { return }
        events.append(.click(tool == .rightClick ? .right : .left))
        if tool == .rightClick { tool = nil }
    }

    /// Where the pointer surface's picture is; nil with no surface.
    private var pointerView: TouchRect? {
        targets.lazy.compactMap { if case .pointer(let view) = $0.kind { view } else { nil } }.first
    }

    public mutating func ended(_ touch: Int, time t: Double) {
        now = max(now, t)
        guard let f = fingers.removeValue(forKey: touch) else { return }
        order.removeAll { $0 == touch }
        let target = targets[f.target]
        if case .stick = target.kind, !f.thumb, t - f.began <= doubleTapWindow,
           Self.distance(f.origin, f.at) < target.frame.width / 4 {
            lastTap[target.id] = t
        }
        if target.forSpot, case .button(let a, _) = target.kind, onSpot, pressEnd == nil, !f.crowd, target.frame.contains(f.at) {
            pressEnd = .infinity
            pressing = a
            onSpot = false   // once for each touch
        }
        let tapped = t - f.began <= (aimAhead == nil ? tapTime : pickTime) && f.travel < tapSlop
        if case .pointer(let view) = target.kind { handOver(f, in: view) }
        if case .pointer(let view) = target.kind, f.points {
            if f.button == .right { tool = nil }
            if trackpad, tapped { click() }
            // Aiming from the strip while a thumb steers is play, not a menu: the aim stays ahead.
            if let from = aimAhead, f.button == nil, tool == nil, !f.paired, !f.crowd, t - f.began <= pickTime {
                let dx = f.at.x - f.origin.x, dy = f.at.y - f.origin.y
                if f.travel < tapSlop {
                    if !steering || f.at.y - view.y <= view.height * from {
                        if slideFrom != nil, let p = placed { aimBack = (p.x, p.y); placeDue = true }
                        pick(f.at, in: view)
                    }
                } else if case .off = harvest, !steering, slideFrom == nil, t - f.movedAt <= flickRest, abs(dy) >= flickTravel, abs(dy) >= 2 * abs(dx) {
                    fling = Int(dy * flickGain / scrollStep)
                    onSpot = false
                }
            }
            // A finger held on a target is an aim too: the launch's tap leaves it.
            if harvest == .aiming, tool == nil, !f.paired, t - f.began > pickTime { harvest = .aimed }
        }
        if case .keyStick = target.kind, tapped, !f.crowd, !trackpad, !fingers.values.contains(where: \.points),
           let view = pointerView, view.contains(f.origin) {
            if aimAhead == nil { place(f.origin, in: view); click() } else { pick(f.origin, in: view) }
        }
        switch target.kind {
        case .modifier where f.chord:
            sticky[target.id] = nil
        case .key:
            // The key a latched modifier was down for: it goes up, unless a finger still holds it.
            for (id, s) in sticky where s == .latched && !fingers.values.contains(where: { targets[$0.target].id == id }) {
                sticky[id] = nil
            }
        default:
            break
        }
    }

    /// The system took the finger back (a gesture it was part of): what it
    /// held is let go, a toggle it flipped flips back, and no tap is counted.
    public mutating func cancelled(_ touch: Int, time t: Double) {
        now = max(now, t)
        guard let f = fingers.removeValue(forKey: touch) else { return }
        order.removeAll { $0 == touch }
        let target = targets[f.target]
        if case .pointer(let view) = target.kind { handOver(f, in: view) }
        if case .button(_, .toggle) = target.kind {
            if toggled.contains(target.id) { toggled.remove(target.id) } else { toggled.insert(target.id) }
        }
        if case .tool = target.kind, let b = f.before { tool = b.tool; trackpad = b.trackpad }
        if case .modifier = target.kind { sticky[target.id] = f.stickyBefore }
    }

    /// Between touches: the clock of a repeating button, a pick, a flick and a harvest's hold.
    public mutating func tick(time t: Double) {
        now = max(now, t)
        // A tick after the press ended, so the button is up before the pointer goes.
        if placeDue, pressEnd == nil {
            placeDue = false
            if let f = fingers.values.first(where: { $0.points && !$0.paired }), case .pointer(let view) = targets[f.target].kind,
               tool != .scroll, harvest != .aimed || inBase || f.travel >= tapSlop {
                place(f.at, in: view, ahead: f.button == nil)
            } else if let a = aimBack {
                onSpot = false
                send(a.x, a.y)
            }
            aimBack = nil
        }
        if let end = pressEnd { pressEnd = end == .infinity ? now + pressTime : now < end ? end : nil }
        if fling != 0 {
            events.append(.wheel(fling.signum()))
            fling -= fling.signum()
        }
        if let i = waitingToHold, now - (fingers[i]?.began ?? now) > pickTime { fingers[i]?.button = .right }
    }

    /// The finger a harvest's hold is timed for.
    private var waitingToHold: Int? {
        guard case .running = harvest, !inBase, tool == nil, !trackpad else { return nil }
        return fingers.first {
            $0.value.points && $0.value.button == nil && !$0.value.paired && $0.value.travel < holdSlop && others($0.key).isEmpty
        }?.key
    }

    public mutating func releaseAll() {
        harvest = .off
        scrolled = 0
        fling = 0
        fingers = [:]
        order = []
        toggled = []
        lastTap = [:]
        events = []
        pressEnd = nil
        placeDue = false
        slideFrom = nil
        aimBack = nil
        onSpot = false
        motion.reset()
        tool = nil
        sticky = [:]
        latchedAt = [:]
    }

    /// The output with the events since the last call (`output` has none).
    public mutating func takeOutput() -> TouchOutput {
        var out = output
        out.events = events
        events = []
        return out
    }

    /// Whether the caller should call `tick`: a repeating button is held, a pick's press is on, a flick is
    /// scrolling, or a harvest's hold is due.
    public var needsClock: Bool {
        pressEnd != nil || placeDue || fling != 0 || waitingToHold != nil || fingers.values.contains { if case .button(_, .repeat) = targets[$0.target].kind { return true }; return false }
    }

    /// Whether any finger is on a control.
    public var touching: Bool { !fingers.isEmpty }

    /// The controls to draw as held (amber): a finger on them, toggled on, a tool on, or a sticky modifier down.
    public var held: Set<String> {
        var out = Set(fingers.values.map { targets[$0.target].id }).union(toggled).union(sticky.keys)
        for t in targets {
            if case .tool(let x) = t.kind, x == .trackpad ? trackpad : x == tool { out.insert(t.id) }
        }
        return out
    }

    /// Where a magnifier shows what is under the pointing finger: with tap to
    /// click, while it is down (not scrolling); nil otherwise.
    public var magnifier: TouchPoint? {
        guard !trackpad, tool != .scroll, let f = fingers.values.first(where: \.points) else { return nil }
        return f.at
    }

    /// A stick's thumb: where it started and its deflection (x right, y up, within the unit circle).
    public func stick(_ id: String) -> (origin: TouchPoint, x: Double, y: Double)? {
        guard let f = strongest(id) else { return nil }
        let d = deflection(f)
        return (f.origin, d.x, d.y)
    }

    /// Where the fingers on a control are now, in the order they went down (the look area's rings).
    public func points(on id: String) -> [TouchPoint] {
        order.compactMap { fingers[$0] }.filter { targets[$0.target].id == id }.map(\.at)
    }

    public var output: TouchOutput {
        var out = TouchOutput()
        for id in toggled {
            if let t = targets.first(where: { $0.id == id }), case .button(let a, _) = t.kind { out.apply(a) }
        }
        for t in targets where sticky[t.id] != nil {
            if case .modifier(let vk) = t.kind { out.apply(.key(vk, [])) }
        }
        if pressEnd != nil { out.apply(pressing) }
        var sticks: [PadControl: (x: Double, y: Double)] = [:]
        for touch in order {
            guard let f = fingers[touch] else { continue }
            switch targets[f.target].kind {
            case .button where targets[f.target].forSpot:
                break
            case .button(let a, .hold):
                out.apply(a)
            case .button(let a, .repeat):
                let phase = (now - f.began).truncatingRemainder(dividingBy: repeatInterval)
                if phase < repeatInterval / 2 { out.apply(a) }
            case .button(_, .toggle):
                break
            case .stick(let s, _):
                let d = deflection(f)
                if let held = sticks[s], held.x * held.x + held.y * held.y >= d.x * d.x + d.y * d.y {} else { sticks[s] = d }
                if f.thumb, let thumb = s.thumb { out.pad.press(thumb) }
            case .dpad(let four):
                for a in dpadActions(f, four) { out.apply(a) }
            case .keyStick(let four, _):
                for i in f.keys.sorted() where i < four.count { out.apply(four[i]) }
            case .pointer:
                if let b = f.button { out.apply(.mouse(b)) }
            case .look, .tool:
                break
            case .key(let vk), .modifier(let vk):
                out.apply(.key(vk, []))
            }
        }
        if let l = sticks[.leftStick] { out.pad.lx = Float(l.x); out.pad.ly = Float(l.y) }
        if let r = sticks[.rightStick] { out.pad.rx = Float(r.x); out.pad.ry = Float(r.y) }
        return out
    }

    private func strongest(_ id: String) -> Finger? {
        fingers.values.filter { targets[$0.target].id == id }.max { a, b in
            let da = deflection(a), db = deflection(b)
            return da.x * da.x + da.y * da.y < db.x * db.x + db.y * db.y
        }
    }

    private func deflection(_ f: Finger) -> (x: Double, y: Double) {
        let r = max(1, targets[f.target].frame.width / 2)
        var x = (f.at.x - f.origin.x) / r, y = (f.origin.y - f.at.y) / r
        guard x.isFinite, y.isFinite else { return (0, 0) }
        let len = (x * x + y * y).squareRoot()
        if len > 1 { x /= len; y /= len }
        return (x, y)
    }

    private func dpadActions(_ f: Finger, _ four: [InputAction]) -> [InputAction] {
        guard four.count == 4 else { return [] }
        let frame = targets[f.target].frame, c = frame.center
        let half = max(1, min(frame.width, frame.height) / 2)
        let vx = (f.at.x - c.x) / half, vy = (f.at.y - c.y) / half
        let len = (vx * vx + vy * vy).squareRoot()
        guard len >= dpadDeadZone else { return [] }
        // Each direction holds within 67.5° of its axis: 8 ways, the diagonals both.
        let k = 0.3827 * len   // sin 22.5°
        var out: [InputAction] = []
        if vy < -k { out.append(four[0]) }
        if vy > k { out.append(four[1]) }
        if vx < -k { out.append(four[2]) }
        if vx > k { out.append(four[3]) }
        return out
    }

    private static func distance(_ a: TouchPoint, _ b: TouchPoint) -> Double {
        ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot()
    }
}
