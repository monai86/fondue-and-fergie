import AppKit
import SceneKit

/// Non-activating transparent panel so interacting with Fondue & Fergie never steals focus from active apps!
final class PetOverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Custom SCNView that routes clicks, petting hover-rubs, drags, and right-clicks to DesktopOverlayController
final class PetSceneView: SCNView {
    weak var controller: DesktopOverlayController?

    override func mouseDown(with event: NSEvent) {
        controller?.handleMouseDown(event: event)
    }

    override func mouseDragged(with event: NSEvent) {
        controller?.handleMouseDragged(event: event)
    }

    override func mouseUp(with event: NSEvent) {
        controller?.handleMouseUp(event: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        controller?.handleRightMouseDown(event: event)
    }
}

private struct FloatingBubble {
    let id: Int
    let node: SCNNode
    var pos: SIMD2<Float>
    var vel: SIMD2<Float>
    var baseY: Float
    var phase: Float
    var age: Float
    let lifetime: Float
}

private enum MessKind {
    case poop
    case pee
}

private struct DesktopMess {
    let id: Int
    let kind: MessKind
    let node: SCNNode
    let pos: SIMD2<Float>
    var age: Float
    let maxLifetime: Float
}

@MainActor
final class DesktopOverlayController: NSObject {
    let panel: PetOverlayPanel
    let scnView: PetSceneView
    let scene: SCNScene
    let cameraNode: SCNNode

    let fondue: BunnyAgent
    let fergie: BunnyAgent
    var bunnies: [BunnyAgent] { [fondue, fergie] }

    var followCursorMode: Bool = false
    var brushMode: Bool = AppSettings.brushMode {
        didSet { AppSettings.brushMode = brushMode }
    }
    var batterySaver: Bool = AppSettings.batterySaver {
        didSet { AppSettings.batterySaver = batterySaver }
    }
    var hideWhenFullscreen: Bool = AppSettings.hideWhenFullscreen {
        didSet {
            AppSettings.hideWhenFullscreen = hideWhenFullscreen
            checkFullscreenState()
        }
    }
    var laserMode: Bool = false {
        didSet {
            updateLaserVisibility()
        }
    }
    var showOutline: Bool = true {
        didSet {
            AppSettings.showOutline = showOutline
            for bunny in bunnies {
                for node in bunny.rig.outlineNodes {
                    node.isHidden = !showOutline
                }
            }
        }
    }

    /// User-requested hide (menu toggle)
    var isPausedHidden: Bool = false {
        didSet { applyVisibility() }
    }

    // Automatic suspension reasons (battery saver): screen asleep, user switched away, fullscreen app in front
    private var screensAsleep = false
    private var sessionInactive = false
    private var fullscreenAppActive = false
    private var isEffectivelyHidden = false
    private var fullscreenPollTimer: Timer?
    private var lastSaveTime: CFTimeInterval = CACurrentMediaTime()
    private var currentTargetFPS: Int = 60

    private func applyVisibility() {
        let hidden = isPausedHidden || screensAsleep || sessionInactive || (hideWhenFullscreen && fullscreenAppActive)
        guard hidden != isEffectivelyHidden else { return }
        isEffectivelyHidden = hidden
        if hidden {
            panel.orderOut(nil)
            scnView.isPlaying = false
        } else {
            panel.orderFrontRegardless()
            scnView.isPlaying = true
            lastTickTime = CACurrentMediaTime()
        }
    }

    // Active treat (carrot / strawberry / hay)
    private var treatNode: SCNNode?
    private var treatWorldPos: SIMD2<Float>?
    private var activeTreatKind: TreatKind?

    // Active bouncy Play Ball
    private var ballNode: SCNNode?
    private var ballMeshHolder: SCNNode?
    private var ballPos: SIMD2<Float>?
    private var ballVel: SIMD2<Float> = .zero
    private var ballHeightY: Float = 0
    private var ballVelY: Float = 0
    var hasActiveBall: Bool { ballNode != nil }

    // Floating soap bubbles
    private var bubbles: [FloatingBubble] = []
    private var nextBubbleId: Int = 1

    // Poop pellets & Pee puddles (clickable to clean up!)
    private var messes: [DesktopMess] = []
    private var nextMessId: Int = 1

    // Laser pointer dot
    private var laserNode: SCNNode?

    private var draggedBunny: BunnyAgent?
    private var dragStartPoint: NSPoint = .zero
    private var didActuallyDrag: Bool = false
    private var lastMouseScreenPos: NSPoint = NSEvent.mouseLocation
    private var lastCursorWorldPos: SIMD2<Float>?
    private var isContextMenuOpen: Bool = false

    // Petting gesture recognizer (requires back-and-forth rubbing or circling, not just passing across!)
    private var petGestureBunny: BunnyAgent?
    private var petLastMoveDir: NSPoint?
    private var petDirectionChanges: Int = 0
    private var petTravelDist: CGFloat = 0
    private var petIsActive: Bool = false
    private var petLastHoverTime: CFTimeInterval = 0

    private var updateTimer: Timer?
    private var lastTickTime: CFTimeInterval = CACurrentMediaTime()
    private var lastUserInteractionTime: CFTimeInterval = CACurrentMediaTime()
    private var currentScreenFrame: NSRect = .zero

    private func markUserInteraction() {
        lastUserInteractionTime = CACurrentMediaTime()
    }

    private var worldBounds: (minX: Float, maxX: Float, minZ: Float, maxZ: Float) = (-7, 7, -6, 6)

    override init() {
        let screenFrame = NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        self.currentScreenFrame = screenFrame

        self.panel = PetOverlayPanel(
            contentRect: screenFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.scene = SCNScene()
        self.scnView = PetSceneView(frame: NSRect(origin: .zero, size: screenFrame.size))
        self.cameraNode = SCNNode()

        self.fondue = BunnyAgent(kind: .fondue, startPosition: SIMD2<Float>(-1.3, 1.5))
        self.fergie = BunnyAgent(kind: .fergie, startPosition: SIMD2<Float>(1.3, 1.5))

        super.init()

        configurePanel()
        configureScene()
        configureBunnies()
        recomputeWorldBounds()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScreenChange),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )

        restoreSavedState()
        setupPowerObservers()
        startLoop()
    }

    // MARK: - Saved State

    private func restoreSavedState() {
        let scale = AppSettings.scale
        fondue.baseScale = scale
        fergie.baseScale = scale
        fondue.isVisible = AppSettings.isVisible(.fondue)
        fergie.isVisible = AppSettings.isVisible(.fergie)
        fondue.currentAccessory = AppSettings.accessory(.fondue)
        fergie.currentAccessory = AppSettings.accessory(.fergie)
        showOutline = AppSettings.showOutline
        for bunny in bunnies {
            if let p = AppSettings.position(bunny.kind) {
                bunny.position = p
                bunny.clampPositionToBounds(worldBounds)
                bunny.syncRootTransform()
            }
        }
    }

    func saveState() {
        for bunny in bunnies {
            AppSettings.setPosition(bunny.kind, bunny.position)
        }
    }

    // MARK: - Battery Saver

    private func setupPowerObservers() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        wsCenter.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensAsleep = true; self?.applyVisibility() }
        }
        wsCenter.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensAsleep = false; self?.applyVisibility() }
        }
        wsCenter.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.sessionInactive = true; self?.applyVisibility() }
        }
        wsCenter.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.sessionInactive = false; self?.applyVisibility() }
        }
        wsCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkFullscreenState() }
        }
        wsCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkFullscreenState() }
        }

        // Poll occasionally too (fullscreen can toggle without app activation changes)
        fullscreenPollTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkFullscreenState() }
        }
    }

    private func checkFullscreenState() {
        let isFull = hideWhenFullscreen && frontmostAppIsFullscreen()
        if isFull != fullscreenAppActive {
            fullscreenAppActive = isFull
            applyVisibility()
        }
    }

    /// Detects a fullscreen window of the frontmost app on our screen (videos, games, Keynote, fullscreen apps).
    /// Uses only window bounds + owner PID, so no Screen Recording permission is needed.
    private func frontmostAppIsFullscreen() -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let screen = panel.screen ?? NSScreen.main else { return false }
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        let screenSize = screen.frame.size
        for w in list {
            guard let pid = w[kCGWindowOwnerPID as String] as? Int32, pid == front.processIdentifier,
                  let layer = w[kCGWindowLayer as String] as? Int, layer == 0,
                  let boundsDict = w[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict) else { continue }
            if bounds.width >= screenSize.width - 1 && bounds.height >= screenSize.height - 1 {
                return true
            }
        }
        return false
    }

    /// Chooses a frame rate: 60 while playing, 30 when calm, 15 when both bunnies are napping.
    private func chooseTargetFPS(hovering: Bool) -> Int {
        guard batterySaver else { return 60 }
        let busy = draggedBunny != nil || hovering || laserMode || ballNode != nil || !bubbles.isEmpty || treatNode != nil || isContextMenuOpen
        var fps: Int
        if busy {
            fps = 60
        } else {
            let visible = bunnies.filter { $0.isVisible }
            if !visible.isEmpty && visible.allSatisfy({ $0.isResting }) {
                fps = 15
            } else {
                fps = 30
            }
        }
        if ProcessInfo.processInfo.isLowPowerModeEnabled {
            fps = min(fps, 30)
        }
        return fps
    }

    private func configurePanel() {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        scnView.controller = self
        scnView.scene = scene
        scnView.backgroundColor = .clear
        scnView.wantsLayer = true
        scnView.layer?.backgroundColor = NSColor.clear.cgColor
        scnView.allowsCameraControl = false
        scnView.antialiasingMode = .multisampling4X
        scnView.preferredFramesPerSecond = 60
        scnView.isPlaying = true
        scnView.autoresizingMask = [.width, .height]

        panel.contentView = scnView
        panel.orderFrontRegardless()
    }

    private func configureScene() {
        scene.background.contents = NSColor.clear

        let camera = SCNCamera()
        camera.usesOrthographicProjection = true
        camera.orthographicScale = Double(max(4.8, currentScreenFrame.height / 155.0))
        camera.zNear = 0.1
        camera.zFar = 120.0

        let tilt: CGFloat = 0.56
        let dist: CGFloat = 24.0
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(0, dist * sin(tilt), dist * cos(tilt))
        cameraNode.eulerAngles = SCNVector3(-tilt, 0, 0)
        scene.rootNode.addChildNode(cameraNode)
        scnView.pointOfView = cameraNode

        scene.lightingEnvironment.contents = makeStudioEnvironmentTexture()
        scene.lightingEnvironment.intensity = 0.42

        let keyLight = SCNLight()
        keyLight.type = .directional
        keyLight.color = NSColor(calibratedRed: 1.0, green: 0.98, blue: 0.94, alpha: 1.0)
        keyLight.intensity = 520
        let keyNode = SCNNode()
        keyNode.light = keyLight
        keyNode.eulerAngles = SCNVector3(-0.88, 0.50, 0)
        scene.rootNode.addChildNode(keyNode)

        let fillLight = SCNLight()
        fillLight.type = .directional
        fillLight.color = NSColor(calibratedRed: 0.92, green: 0.95, blue: 1.0, alpha: 1.0)
        fillLight.intensity = 220
        let fillNode = SCNNode()
        fillNode.light = fillLight
        fillNode.eulerAngles = SCNVector3(-0.55, -0.82, 0)
        scene.rootNode.addChildNode(fillNode)

        let rimLight = SCNLight()
        rimLight.type = .directional
        rimLight.color = NSColor(calibratedRed: 1.0, green: 0.96, blue: 0.92, alpha: 1.0)
        rimLight.intensity = 180
        let rimNode = SCNNode()
        rimNode.light = rimLight
        rimNode.eulerAngles = SCNVector3(-0.35, .pi, 0)
        scene.rootNode.addChildNode(rimNode)

        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.color = NSColor(calibratedRed: 0.98, green: 0.97, blue: 0.96, alpha: 1.0)
        ambient.intensity = 150
        let ambientNode = SCNNode()
        ambientNode.light = ambient
        scene.rootNode.addChildNode(ambientNode)
    }

    private func makeStudioEnvironmentTexture() -> NSImage {
        let size = NSSize(width: 256, height: 128)
        let image = NSImage(size: size)
        image.lockFocus()
        if let ctx = NSGraphicsContext.current?.cgContext {
            let colors = [
                NSColor(calibratedRed: 0.82, green: 0.84, blue: 0.88, alpha: 1.0).cgColor,
                NSColor(calibratedRed: 0.96, green: 0.95, blue: 0.94, alpha: 1.0).cgColor,
                NSColor(calibratedRed: 1.0, green: 0.99, blue: 0.97, alpha: 1.0).cgColor
            ] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 0.55, 1.0]) {
                ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: size.height), options: [])
            }
        }
        image.unlockFocus()
        return image
    }

    private func configureBunnies() {
        for bunny in bunnies {
            scene.rootNode.addChildNode(bunny.rig.rootNode)
            bunny.onSpawnBadge = { [weak self] text, color, pos in
                self?.spawnFloatingBadge(text: text, color: color, at: pos)
            }
            bunny.onEatTreatComplete = { [weak self] in
                self?.removeTreat()
            }
            bunny.onBoopBall = { [weak self] impulse in
                self?.applyBallImpulse(impulse)
            }
            bunny.onPopBubble = { [weak self] bubbleId in
                self?.popBubble(id: bubbleId)
            }
            bunny.onSpawnPoop = { [weak self] rumpPos in
                self?.spawnPoopCluster(at: rumpPos)
            }
            bunny.onSpawnPee = { [weak self] rumpPos in
                self?.spawnPeePuddle(at: rumpPos)
            }
            bunny.onThumpShockwave = { [weak self] pos in
                self?.spawnThumpShockwave(at: pos)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.fergie.triggerBinky()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
            self?.fondue.triggerBinky()
        }
    }

    @objc private func handleScreenChange() {
        guard let screen = NSScreen.main else { return }
        currentScreenFrame = screen.frame
        panel.setFrame(screen.frame, display: true)
        cameraNode.camera?.orthographicScale = Double(max(4.8, screen.frame.height / 155.0))
        recomputeWorldBounds()
    }

    private func recomputeWorldBounds() {
        let inset: CGFloat = 72
        let w = scnView.bounds.width
        let h = scnView.bounds.height
        guard w > 200, h > 200 else { return }

        if let bottomLeft = viewPointToGround(NSPoint(x: inset, y: inset)),
           let topRight = viewPointToGround(NSPoint(x: w - inset, y: h - inset - 28)) {
            worldBounds = (
                minX: min(bottomLeft.x, topRight.x),
                maxX: max(bottomLeft.x, topRight.x),
                minZ: min(bottomLeft.y, topRight.y),
                maxZ: max(bottomLeft.y, topRight.y)
            )
        }
    }

    private func startLoop() {
        lastTickTime = CACurrentMediaTime()
        updateTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
        if let timer = updateTimer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private func tick() {
        guard !isEffectivelyHidden else { return }
        let now = CACurrentMediaTime()
        // Battery saver: skip logic ticks to match the current target frame rate
        let minInterval = 1.0 / Double(currentTargetFPS)
        if now - lastTickTime < minInterval - 0.003 { return }
        let dt = Float(min(0.08, max(0.001, now - lastTickTime)))
        lastTickTime = now

        // Autosave bunny positions every 30s
        if now - lastSaveTime > 30 {
            lastSaveTime = now
            saveState()
        }

        let mouseScreen = NSEvent.mouseLocation
        let mouseDX = mouseScreen.x - lastMouseScreenPos.x
        let mouseDY = mouseScreen.y - lastMouseScreenPos.y
        let mouseDelta = hypot(mouseDX, mouseDY)
        lastMouseScreenPos = mouseScreen

        let mouseInWindow = NSPoint(
            x: mouseScreen.x - panel.frame.origin.x,
            y: mouseScreen.y - panel.frame.origin.y
        )
        let cursorWorld = viewPointToGround(mouseInWindow)

        // Compute mouse world velocity for playful ball flicking!
        var cursorWorldVel = SIMD2<Float>.zero
        if let cur = cursorWorld, let prev = lastCursorWorldPos {
            cursorWorldVel = (cur - prev) / max(dt, 0.005)
        }
        lastCursorWorldPos = cursorWorld

        // Update laser dot
        var activeLaserPos: SIMD2<Float>?
        if laserMode, let cur = cursorWorld {
            activeLaserPos = cur
            laserNode?.position = SCNVector3(CGFloat(cur.x), 0.0, CGFloat(cur.y))
        }

        // Update bouncy Play Ball physics + mouse flick interaction!
        updateBall(dt: dt, cursorWorld: cursorWorld, cursorWorldVel: cursorWorldVel)

        // Update floating soap bubbles & auto-fade very old messes
        updateBubbles(dt: dt)
        updateMesses(dt: dt)

        // Check hover hits on bunnies, ball, bubbles, or poop/pee messes for click-through control
        let hoveredBunny = bunnyAt(viewPoint: mouseInWindow)
        let hoveringBall = isPointOnBall(viewPoint: mouseInWindow)
        let hoveringBubble = bubbleAt(viewPoint: mouseInWindow) != nil
        let hoveringMess = messAt(viewPoint: mouseInWindow) != nil
        let shouldCaptureMouse = (hoveredBunny != nil) || hoveringBall || hoveringBubble || hoveringMess || (draggedBunny != nil) || isContextMenuOpen
        if panel.ignoresMouseEvents == shouldCaptureMouse {
            panel.ignoresMouseEvents = !shouldCaptureMouse
        }

        // Petting / Brushing gesture detector:
        // Simply swiping straight across a bunny won't trigger petting — requires rubbing back-and-forth or circling!
        if let hovered = hoveredBunny, draggedBunny == nil, !isContextMenuOpen {
            if petGestureBunny !== hovered {
                petGestureBunny = hovered
                petLastMoveDir = nil
                petDirectionChanges = 0
                petTravelDist = 0
                petIsActive = false
            }
            petLastHoverTime = now

            if mouseDelta > 2.5 {
                petTravelDist += mouseDelta
                let dir = NSPoint(x: mouseDX / mouseDelta, y: mouseDY / mouseDelta)
                if let prev = petLastMoveDir {
                    let dot = prev.x * dir.x + prev.y * dir.y
                    // Detect turns > ~70° (back-and-forth rub OR circular swirl over the bunny!)
                    if dot < 0.35 {
                        petDirectionChanges += 1
                        petLastMoveDir = dir
                    }
                } else {
                    petLastMoveDir = dir
                }

                let requiredTurns = brushMode ? 1 : 2
                let requiredDist: CGFloat = brushMode ? 45.0 : 75.0
                if !petIsActive && petDirectionChanges >= requiredTurns && petTravelDist >= requiredDist {
                    petIsActive = true
                }

                if petIsActive {
                    markUserInteraction()
                    hovered.receivePet(
                        intensity: Float(min(mouseDelta / 20.0, 1.3)),
                        cursorWorld: cursorWorld,
                        isBrushing: brushMode
                    )
                }
            }
        } else if now - petLastHoverTime > 0.55 {
            petGestureBunny = nil
            petLastMoveDir = nil
            petDirectionChanges = 0
            petTravelDist = 0
            petIsActive = false
        }

        // Adapt frame rate (both logic & SceneKit rendering) for battery life
        let targetFPS = chooseTargetFPS(hovering: hoveredBunny != nil || hoveringBall || hoveringBubble || hoveringMess)
        if targetFPS != currentTargetFPS {
            currentTargetFPS = targetFPS
            scnView.preferredFramesPerSecond = targetFPS
        }

        let isUserAwayLong = (now - lastUserInteractionTime) > 22.0 && !followCursorMode && !laserMode && treatWorldPos == nil && ballPos == nil && bubbles.isEmpty
        let hasUnattendedMess = !messes.isEmpty

        // Update both bunnies
        fondue.update(
            dt: dt,
            bounds: worldBounds,
            cursorWorld: cursorWorld,
            followCursor: followCursorMode,
            isUserAwayLong: isUserAwayLong,
            treatPos: treatWorldPos,
            treatKind: activeTreatKind,
            ballPos: ballPos,
            nearestBubble: nearestBubble(to: fondue.position),
            laserPos: activeLaserPos,
            hasUnattendedMess: hasUnattendedMess,
            partner: fergie
        )
        fergie.update(
            dt: dt,
            bounds: worldBounds,
            cursorWorld: cursorWorld,
            followCursor: followCursorMode,
            isUserAwayLong: isUserAwayLong,
            treatPos: treatWorldPos,
            treatKind: activeTreatKind,
            ballPos: ballPos,
            nearestBubble: nearestBubble(to: fergie.position),
            laserPos: activeLaserPos,
            hasUnattendedMess: hasUnattendedMess,
            partner: fondue
        )

        // Two-sphere (Head + Rump) anti-overlap collision solver so Fondue & Fergie can snuggle closely WITHOUT ever clipping!
        resolveBunnyOverlap()
    }

    private func resolveBunnyOverlap() {
        guard fondue.isVisible && fergie.isVisible else { return }
        if fondue.state == .carried || fergie.state == .carried ||
           fondue.isMountedOnPartner || fergie.isMountedOnPartner {
            return
        }

        // Model each bunny as a realistic 2-sphere capsule (Head + Rump along its facing yaw)!
        func spheres(for b: BunnyAgent) -> [(center: SIMD2<Float>, radius: Float)] {
            let fwd = SIMD2<Float>(sin(b.yaw), cos(b.yaw))
            let s = b.baseScale
            let head = (center: b.position + fwd * (0.36 * s), radius: 0.46 * s)
            let rump = (center: b.position - fwd * (0.28 * s), radius: 0.50 * s)
            return [head, rump]
        }

        // Run 2 quick relaxation passes for rock-solid zero-clipping even when nose-to-nose or cuddling!
        for _ in 0..<2 {
            let fSpheres = spheres(for: fondue)
            let gSpheres = spheres(for: fergie)

            for fs in fSpheres {
                for gs in gSpheres {
                    let diff = gs.center - fs.center
                    let dist = simd_length(diff)
                    let minDist = fs.radius + gs.radius
                    if dist < minDist {
                        let dir: SIMD2<Float> = (dist > 0.001) ? (diff / dist) : SIMD2<Float>(1, 0)
                        let push = (minDist - dist) * 0.52
                        fondue.position -= dir * push
                        fergie.position += dir * push
                    }
                }
            }
        }

        fondue.clampPositionToBounds(worldBounds)
        fergie.clampPositionToBounds(worldBounds)
        fondue.syncRootTransform()
        fergie.syncRootTransform()
    }

    // MARK: - Toy Physics (Ball, Bubbles, Laser)

    private func updateBall(dt: Float, cursorWorld: SIMD2<Float>?, cursorWorldVel: SIMD2<Float>) {
        guard let node = ballNode, var pos = ballPos else { return }

        // User can flick/kick the ball just by brushing their mouse past it!
        if let cur = cursorWorld {
            let d = pos - cur
            let dist = simd_length(d)
            let cursorSpeed = simd_length(cursorWorldVel)
            if dist < 0.65 && cursorSpeed > 1.5 {
                let pushDir = (cursorSpeed > 2.0) ? simd_normalize(cursorWorldVel) : (dist > 0.01 ? d / dist : SIMD2<Float>(1, 0))
                let boost = min(10.0, max(4.5, cursorSpeed * 0.45))
                ballVel = pushDir * boost
                ballVelY = max(ballVelY, 2.4)
            }
        }

        // Gravity & bounce
        if ballHeightY > 0 || ballVelY > 0 {
            ballVelY -= 14.0 * dt
            ballHeightY += ballVelY * dt
            if ballHeightY <= 0 {
                ballHeightY = 0
                if abs(ballVelY) > 1.2 {
                    ballVelY = -ballVelY * 0.58
                } else {
                    ballVelY = 0
                }
            }
        }

        // Horizontal movement + smooth desktop friction
        pos += ballVel * dt
        ballVel *= pow(0.38, dt)

        // Bounce cleanly off screen edges!
        if pos.x < worldBounds.minX {
            pos.x = worldBounds.minX
            ballVel.x = abs(ballVel.x) * 0.82
        } else if pos.x > worldBounds.maxX {
            pos.x = worldBounds.maxX
            ballVel.x = -abs(ballVel.x) * 0.82
        }
        if pos.y < worldBounds.minZ {
            pos.y = worldBounds.minZ
            ballVel.y = abs(ballVel.y) * 0.82
        } else if pos.y > worldBounds.maxZ {
            pos.y = worldBounds.maxZ
            ballVel.y = -abs(ballVel.y) * 0.82
        }

        ballPos = pos
        node.position = SCNVector3(CGFloat(pos.x), 0, CGFloat(pos.y))
        if let holder = ballMeshHolder {
            holder.position.y = CGFloat(0.26 + ballHeightY)
            // Roll visually matching velocity!
            holder.eulerAngles.x += CGFloat(ballVel.y * dt * 2.5)
            holder.eulerAngles.z -= CGFloat(ballVel.x * dt * 2.5)
        }
    }

    private func applyBallImpulse(_ impulse: SIMD2<Float>) {
        ballVel = impulse
        ballVelY = max(ballVelY, Float.random(in: 2.0...3.8))
    }

    private func updateBubbles(dt: Float) {
        var remaining: [FloatingBubble] = []
        for var b in bubbles {
            b.age += dt
            if b.age >= b.lifetime {
                b.node.removeFromParentNode()
                continue
            }
            b.pos += b.vel * dt
            // Gently wrap/bounce inside bounds
            if b.pos.x < worldBounds.minX || b.pos.x > worldBounds.maxX {
                b.vel.x = -b.vel.x
            }
            if b.pos.y < worldBounds.minZ || b.pos.y > worldBounds.maxZ {
                b.vel.y = -b.vel.y
            }
            let bobY = b.baseY + sin(b.age * 2.6 + b.phase) * 0.28
            b.node.position = SCNVector3(CGFloat(b.pos.x), CGFloat(bobY), CGFloat(b.pos.y))
            let wobble = 1.0 + sin(b.age * 4.0 + b.phase) * 0.06
            b.node.scale = SCNVector3(CGFloat(wobble), CGFloat(1.0 / wobble), CGFloat(wobble))
            remaining.append(b)
        }
        bubbles = remaining
    }

    private func nearestBubble(to pos: SIMD2<Float>) -> (id: Int, pos: SIMD2<Float>)? {
        guard !bubbles.isEmpty else { return nil }
        var best: (id: Int, pos: SIMD2<Float>, dist: Float)?
        for b in bubbles {
            let d = simd_distance(pos, b.pos)
            if best == nil || d < best!.dist {
                best = (b.id, b.pos, d)
            }
        }
        if let best = best {
            return (best.id, best.pos)
        }
        return nil
    }

    private func popBubble(id: Int) {
        guard let idx = bubbles.firstIndex(where: { $0.id == id }) else { return }
        let b = bubbles.remove(at: idx)
        let popPos = b.node.position
        b.node.removeFromParentNode()
        spawnFloatingBadge(
            text: "✨",
            color: NSColor(calibratedRed: 0.52, green: 0.84, blue: 1.0, alpha: 1.0),
            at: popPos
        )
    }

    private func updateLaserVisibility() {
        if laserMode {
            if laserNode == nil {
                let dot = BunnyModelBuilder.makeLaserDotNode()
                scene.rootNode.addChildNode(dot)
                laserNode = dot
            }
            laserNode?.isHidden = false
        } else {
            laserNode?.removeFromParentNode()
            laserNode = nil
        }
    }

    // MARK: - Coordinate Conversion & Hit Testing

    private func viewPointToGround(_ viewPoint: NSPoint) -> SIMD2<Float>? {
        let near = scnView.unprojectPoint(SCNVector3(viewPoint.x, viewPoint.y, 0))
        let far = scnView.unprojectPoint(SCNVector3(viewPoint.x, viewPoint.y, 1))
        let dy = far.y - near.y
        guard abs(dy) > 0.0001 else { return nil }
        let t = -near.y / dy
        let x = near.x + t * (far.x - near.x)
        let z = near.z + t * (far.z - near.z)
        return SIMD2<Float>(Float(x), Float(z))
    }

    private func bunnyAt(viewPoint: NSPoint) -> BunnyAgent? {
        var best: (bunny: BunnyAgent, dist: CGFloat)?
        for bunny in bunnies where bunny.isVisible {
            let proj = scnView.projectPoint(bunny.worldCenterPosition)
            let d = hypot(CGFloat(proj.x) - viewPoint.x, CGFloat(proj.y) - viewPoint.y)
            let hitRadius: CGFloat = 58.0 * CGFloat(bunny.baseScale)
            if d <= hitRadius {
                if best == nil || d < best!.dist {
                    best = (bunny, d)
                }
            }
        }
        return best?.bunny
    }

    private func isPointOnBall(viewPoint: NSPoint) -> Bool {
        guard let pos = ballPos else { return false }
        let proj = scnView.projectPoint(SCNVector3(CGFloat(pos.x), CGFloat(0.26 + ballHeightY), CGFloat(pos.y)))
        return hypot(CGFloat(proj.x) - viewPoint.x, CGFloat(proj.y) - viewPoint.y) <= 34.0
    }

    private func updateMesses(dt: Float) {
        var remaining: [DesktopMess] = []
        for var m in messes {
            m.age += dt
            if m.age >= m.maxLifetime {
                m.node.removeFromParentNode()
                continue
            }
            // Gently fade out in last 4 seconds if untouched
            if m.age > m.maxLifetime - 4.0 {
                let left = max(0, (m.maxLifetime - m.age) / 4.0)
                m.node.opacity = CGFloat(left)
            }
            remaining.append(m)
        }
        messes = remaining
    }

    private func spawnPoopCluster(at center: SIMD2<Float>) {
        // Keep desktop tidy: remove oldest if > 14 messes
        while messes.count > 14 {
            messes.removeFirst().node.removeFromParentNode()
        }
        let count = Int.random(in: 2...4)
        for _ in 0..<count {
            let offset = SIMD2<Float>(Float.random(in: -0.22...0.22), Float.random(in: -0.22...0.22))
            let pos = center + offset
            let node = BunnyModelBuilder.makePoopPelletNode()
            node.position = SCNVector3(CGFloat(pos.x), 0.14, CGFloat(pos.y))
            scene.rootNode.addChildNode(node)

            let drop = SCNAction.move(to: SCNVector3(CGFloat(pos.x), 0, CGFloat(pos.y)), duration: 0.18)
            drop.timingMode = .easeIn
            node.runAction(drop)

            messes.append(DesktopMess(
                id: nextMessId,
                kind: .poop,
                node: node,
                pos: pos,
                age: 0,
                maxLifetime: 55.0
            ))
            nextMessId += 1
        }
    }

    private func spawnPeePuddle(at pos: SIMD2<Float>) {
        while messes.count > 14 {
            messes.removeFirst().node.removeFromParentNode()
        }
        let node = BunnyModelBuilder.makePeePuddleNode()
        node.position = SCNVector3(CGFloat(pos.x), 0, CGFloat(pos.y))
        node.scale = SCNVector3(0.15, 1.0, 0.15)
        scene.rootNode.addChildNode(node)

        let spread = SCNAction.scale(to: 1.0, duration: 0.55)
        spread.timingMode = .easeOut
        node.runAction(spread)

        messes.append(DesktopMess(
            id: nextMessId,
            kind: .pee,
            node: node,
            pos: pos,
            age: 0,
            maxLifetime: 50.0
        ))
        nextMessId += 1
    }

    private func cleanMess(id: Int) {
        guard let idx = messes.firstIndex(where: { $0.id == id }) else { return }
        let m = messes.remove(at: idx)
        let pos = m.node.position
        m.node.removeFromParentNode()
        spawnFloatingBadge(
            text: "✨",
            color: NSColor(calibratedRed: 0.45, green: 0.88, blue: 0.72, alpha: 1.0),
            at: SCNVector3(pos.x, pos.y + 0.35, pos.z)
        )
        // Nearby bunny appreciates a clean floor!
        for b in bunnies where b.isVisible && simd_distance(b.position, m.pos) < 3.5 {
            b.receiveThankYouForCleaning()
        }
    }

    func cleanAllMesses() {
        markUserInteraction()
        for m in messes {
            let pos = m.node.position
            m.node.removeFromParentNode()
            spawnFloatingBadge(
                text: "✨",
                color: NSColor(calibratedRed: 0.45, green: 0.88, blue: 0.72, alpha: 1.0),
                at: SCNVector3(pos.x, pos.y + 0.35, pos.z)
            )
        }
        messes.removeAll()
        fondue.receiveThankYouForCleaning()
        fergie.receiveThankYouForCleaning()
    }

    private func spawnThumpShockwave(at pos: SIMD2<Float>) {
        let ring = BunnyModelBuilder.makeThumpRingNode()
        ring.position = SCNVector3(CGFloat(pos.x), 0.03, CGFloat(pos.y))
        ring.scale = SCNVector3(0.35, 1.0, 0.35)
        scene.rootNode.addChildNode(ring)

        let expand = SCNAction.scale(to: 2.8, duration: 0.42)
        expand.timingMode = .easeOut
        let fade = SCNAction.fadeOut(duration: 0.42)
        ring.runAction(.sequence([.group([expand, fade]), .removeFromParentNode()]))
    }

    private func messAt(viewPoint: NSPoint) -> Int? {
        for m in messes {
            let proj = scnView.projectPoint(m.node.position)
            let hitRadius: CGFloat = (m.kind == .pee) ? 34.0 : 22.0
            if hypot(CGFloat(proj.x) - viewPoint.x, CGFloat(proj.y) - viewPoint.y) <= hitRadius {
                return m.id
            }
        }
        return nil
    }

    private func bubbleAt(viewPoint: NSPoint) -> Int? {
        for b in bubbles {
            let proj = scnView.projectPoint(b.node.position)
            if hypot(CGFloat(proj.x) - viewPoint.x, CGFloat(proj.y) - viewPoint.y) <= 32.0 {
                return b.id
            }
        }
        return nil
    }

    // MARK: - Direct Mouse Interactions

    func handleMouseDown(event: NSEvent) {
        markUserInteraction()
        let pt = scnView.convert(event.locationInWindow, from: nil)

        // Click a soap bubble to pop it!
        if let bid = bubbleAt(viewPoint: pt) {
            popBubble(id: bid)
            return
        }

        // Click poop 💩 or pee puddle 💧 to sweep/mop it clean!
        if let mid = messAt(viewPoint: pt) {
            cleanMess(id: mid)
            return
        }

        // Click the Play Ball to kick/bounce it across the screen!
        if isPointOnBall(viewPoint: pt) {
            let angle = Float.random(in: 0...(Float.pi * 2))
            applyBallImpulse(SIMD2<Float>(cos(angle), sin(angle)) * Float.random(in: 6.5...9.5))
            return
        }

        guard let bunny = bunnyAt(viewPoint: pt) else { return }

        // Double-click a bunny -> adorable Begging / Stand-up on 2 legs facing you!
        if event.clickCount == 2 {
            bunny.triggerBeg()
            draggedBunny = nil
            return
        }

        draggedBunny = bunny
        dragStartPoint = pt
        didActuallyDrag = false
    }

    func handleMouseDragged(event: NSEvent) {
        guard let bunny = draggedBunny else { return }
        let pt = scnView.convert(event.locationInWindow, from: nil)
        if !didActuallyDrag && hypot(pt.x - dragStartPoint.x, pt.y - dragStartPoint.y) > 7 {
            didActuallyDrag = true
            bunny.startCarry()
        }
        if didActuallyDrag, let groundPos = viewPointToGround(pt) {
            bunny.updateCarry(worldGroundPos: groundPos, dt: 1.0 / 60.0)
        }
    }

    func handleMouseUp(event: NSEvent) {
        guard let bunny = draggedBunny else { return }
        if didActuallyDrag {
            bunny.endCarry()
        } else {
            let pt = scnView.convert(event.locationInWindow, from: nil)
            let curWorld = viewPointToGround(pt)
            if bunny.state == .sleep || bunny.state == .loaf {
                bunny.receivePet(intensity: 1.8, cursorWorld: curWorld)
            } else {
                bunny.triggerBinky()
            }
        }
        draggedBunny = nil
        didActuallyDrag = false
    }

    func handleRightMouseDown(event: NSEvent) {
        let pt = scnView.convert(event.locationInWindow, from: nil)
        guard let bunny = bunnyAt(viewPoint: pt) else { return }

        let menu = NSMenu(title: bunny.kind.thaiName)

        let header = NSMenuItem(title: "🐰 \(bunny.kind.thaiName)", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        addContextAction(to: menu, title: "❤️ ลูบหัวน้อง (หันหน้ามาหา)") { [weak self] in
            bunny.receivePet(intensity: 2.2, cursorWorld: self?.viewPointToGround(pt))
        }
        addContextAction(to: menu, title: "🥺 ยืน 2 ขาอ้อนขอขนม") {
            bunny.triggerBeg()
        }
        addContextAction(to: menu, title: "✨ กระโดดดีใจ (Binky!)") {
            bunny.triggerBinky()
        }
        addContextAction(to: menu, title: "🧼 ล้างหน้า + เช็ดหู (Groom)") {
            bunny.enterState(.groom, duration: 4.8)
        }
        addContextAction(to: menu, title: "🤧 จาม ฮัดชิ้ว! (Sneeze)") {
            bunny.enterState(.sneeze)
        }
        addContextAction(to: menu, title: "🐾 ทุบเท้า ตึง!! (Thump!)") {
            bunny.enterState(.thump)
        }
        addContextAction(to: menu, title: "🐾 ขุดพื้นดุ๊กดิ๊ก (Dig)") {
            bunny.enterState(.dig)
        }
        addContextAction(to: menu, title: "🧘 บิดขี้เกียจ + หาว (Stretch & Yawn)") {
            bunny.enterState(.stretch)
        }
        addContextAction(to: menu, title: "💤 นอนแผ่ตะแคง (Bunny Flop!)") {
            bunny.enterState(.flop, duration: 14.0)
        }
        addContextAction(to: menu, title: "🦸 นอนแผ่ยืดขาหลัง (Sploot)") {
            bunny.enterState(.sploot, duration: 12.0)
        }
        addContextAction(to: menu, title: "💩 อุนจิ / 💧 ฉี่ (คลิกเก็บกวาดได้!)") {
            bunny.enterState(Bool.random() ? .poop : .pee)
        }
        addContextAction(to: menu, title: "💋 คลอเคลียเลียหัวอีกตัว") {
            bunny.enterState(.mutualGroom)
        }
        addContextAction(to: menu, title: "💕 วิ่งวนติดสัตว์ใส่อีกตัว!") { [weak self] in
            self?.triggerCourtshipPlay(initiator: bunny)
        }

        menu.addItem(.separator())

        addContextAction(to: menu, title: "🥕 โยนแครอทตรงนี้") { [weak self] in
            if let pos = self?.viewPointToGround(pt) {
                self?.dropTreat(kind: .carrot, at: pos)
            }
        }
        addContextAction(to: menu, title: "🍓 โยนสตรอว์เบอร์รีตรงนี้") { [weak self] in
            if let pos = self?.viewPointToGround(pt) {
                self?.dropTreat(kind: .strawberry, at: pos)
            }
        }
        addContextAction(to: menu, title: "🧶 โยนลูกบอลเล่นกัน!") { [weak self] in
            self?.spawnPlayBall()
        }
        addContextAction(to: menu, title: "🫧 เป่าฟองสบู่!") { [weak self] in
            self?.spawnBubbles()
        }
        addContextAction(to: menu, title: "💕 เรียกอีกตัวมาเล่นด้วยกัน") { [weak self] in
            self?.triggerDuoCuddle()
        }

        menu.addItem(.separator())
        let accMenu = NSMenu()
        for acc in BunnyAccessory.allCases {
            let item = NSMenuItem(title: acc.thaiTitle, action: #selector(handleContextMenuItem(_:)), keyEquivalent: "")
            item.target = self
            item.state = (bunny.currentAccessory == acc) ? .on : .off
            contextCallbacks[item] = {
                bunny.currentAccessory = acc
            }
            accMenu.addItem(item)
        }
        let accRoot = NSMenuItem(title: "🎀 แต่งตัวให้\(bunny.kind.thaiName)", action: nil, keyEquivalent: "")
        accRoot.submenu = accMenu
        menu.addItem(accRoot)

        isContextMenuOpen = true
        NSMenu.popUpContextMenu(menu, with: event, for: scnView)
        isContextMenuOpen = false
    }

    private var contextCallbacks: [NSMenuItem: () -> Void] = [:]

    private func addContextAction(to menu: NSMenu, title: String, handler: @escaping () -> Void) {
        let item = NSMenuItem(title: title, action: #selector(handleContextMenuItem(_:)), keyEquivalent: "")
        item.target = self
        contextCallbacks[item] = handler
        menu.addItem(item)
    }

    @objc private func handleContextMenuItem(_ sender: NSMenuItem) {
        let cb = contextCallbacks[sender]
        contextCallbacks.removeAll()
        cb?()
    }

    // MARK: - Public Actions (for Menu Bar)

    func dropTreatAtRandomSpot(kind: TreatKind) {
        let rx = Float.random(in: (worldBounds.minX * 0.65)...(worldBounds.maxX * 0.65))
        let rz = Float.random(in: (worldBounds.minZ * 0.65)...(worldBounds.maxZ * 0.65))
        dropTreat(kind: kind, at: SIMD2<Float>(rx, rz))
    }

    func dropTreat(kind: TreatKind, at pos: SIMD2<Float>) {
        removeTreat()
        let node = BunnyModelBuilder.makeTreatNode(kind: kind)
        node.position = SCNVector3(CGFloat(pos.x), 3.0, CGFloat(pos.y))
        scene.rootNode.addChildNode(node)

        let drop = SCNAction.move(to: SCNVector3(CGFloat(pos.x), 0, CGFloat(pos.y)), duration: 0.35)
        drop.timingMode = .easeIn
        let bounceUp = SCNAction.moveBy(x: 0, y: 0.32, z: 0, duration: 0.14)
        bounceUp.timingMode = .easeOut
        let bounceDown = SCNAction.moveBy(x: 0, y: -0.32, z: 0, duration: 0.14)
        bounceDown.timingMode = .easeIn
        node.runAction(.sequence([drop, bounceUp, bounceDown]))

        treatNode = node
        treatWorldPos = pos
        activeTreatKind = kind
    }

    func removeTreat() {
        treatNode?.removeFromParentNode()
        treatNode = nil
        treatWorldPos = nil
        activeTreatKind = nil
    }

    func togglePlayBall() {
        if hasActiveBall {
            removePlayBall()
        } else {
            spawnPlayBall()
        }
    }

    func spawnPlayBall() {
        removePlayBall()
        let node = BunnyModelBuilder.makePlayBallNode()
        let start = SIMD2<Float>(
            Float.random(in: (worldBounds.minX * 0.4)...(worldBounds.maxX * 0.4)),
            Float.random(in: (worldBounds.minZ * 0.4)...(worldBounds.maxZ * 0.4))
        )
        node.position = SCNVector3(CGFloat(start.x), 0, CGFloat(start.y))
        scene.rootNode.addChildNode(node)

        ballNode = node
        ballMeshHolder = node.childNode(withName: "ball_mesh_holder", recursively: true)
        ballPos = start
        ballHeightY = 2.6
        ballVelY = 0
        ballVel = SIMD2<Float>(Float.random(in: -4.5...4.5), Float.random(in: -3.5...3.5))
    }

    func removePlayBall() {
        ballNode?.removeFromParentNode()
        ballNode = nil
        ballMeshHolder = nil
        ballPos = nil
        ballVel = .zero
    }

    func spawnBubbles(count: Int = 7) {
        for _ in 0..<count {
            let radius = CGFloat.random(in: 0.17...0.26)
            let node = BunnyModelBuilder.makeBubbleNode(radius: radius)
            let start = SIMD2<Float>(
                Float.random(in: (worldBounds.minX * 0.7)...(worldBounds.maxX * 0.7)),
                Float.random(in: (worldBounds.minZ * 0.7)...(worldBounds.maxZ * 0.7))
            )
            let baseY = Float.random(in: 0.55...1.25)
            node.position = SCNVector3(CGFloat(start.x), CGFloat(baseY), CGFloat(start.y))
            scene.rootNode.addChildNode(node)

            let bubble = FloatingBubble(
                id: nextBubbleId,
                node: node,
                pos: start,
                vel: SIMD2<Float>(Float.random(in: -0.9...0.9), Float.random(in: -0.9...0.9)),
                baseY: baseY,
                phase: Float.random(in: 0...(Float.pi * 2)),
                age: 0,
                lifetime: Float.random(in: 14.0...22.0)
            )
            nextBubbleId += 1
            bubbles.append(bubble)
        }
    }

    func triggerBothBinky() {
        fondue.triggerBinky()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            self?.fergie.triggerBinky()
        }
    }

    func triggerBothBeg() {
        fondue.triggerBeg()
        fergie.triggerBeg()
    }

    func triggerDuoCuddle() {
        let center = (fondue.position + fergie.position) * 0.5
        fondue.enterState(.hop, duration: 5.0, target: center + SIMD2<Float>(-0.65, 0))
        fergie.enterState(.cuddlePartner, duration: 10.0)
    }

    func triggerPiggybackPlay() {
        markUserInteraction()
        fondue.enterState(.loaf, duration: 8.0)
        fergie.enterState(.piggybackOnPartner, duration: 6.5)
    }

    func triggerBothFlop() {
        fondue.enterState(.flop, duration: 14.0)
        fergie.enterState(.sploot, duration: 14.0)
    }

    func triggerBothStretchYawn() {
        fondue.enterState(.stretch)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.fergie.enterState(.stretch)
        }
    }

    func triggerCourtshipPlay(initiator: BunnyAgent? = nil) {
        let active = initiator ?? (Bool.random() ? fergie : fondue)
        let other = (active.kind == .fondue) ? fergie : fondue
        other.enterState(.loaf, duration: 9.0)
        active.enterState(.circlePartner, duration: 4.2)
    }

    func triggerMutualGroom() {
        let groomer = Bool.random() ? fondue : fergie
        let receiver = (groomer.kind == .fondue) ? fergie : fondue
        receiver.enterState(.loaf, duration: 8.0)
        groomer.enterState(.mutualGroom, duration: 7.0)
    }

    func triggerNoseBoop() {
        fondue.enterState(.noseBoop, duration: 3.8)
        fergie.enterState(.noseBoop, duration: 3.8)
    }

    func triggerSneeze() {
        (Bool.random() ? fondue : fergie).enterState(.sneeze)
    }

    func triggerThump() {
        fondue.enterState(.thump)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.fergie.enterState(.thump)
        }
    }

    func triggerPoopOrPee(isPee: Bool) {
        let b = Bool.random() ? fondue : fergie
        b.enterState(isPee ? .pee : .poop)
    }

    func setScale(_ scale: Float) {
        AppSettings.scale = scale
        fondue.baseScale = scale
        fergie.baseScale = scale
    }

    func reloadCustomModels() {
        fondue.reloadModel(in: scene.rootNode)
        fergie.reloadModel(in: scene.rootNode)
        // Re-apply outline visibility preference
        let currentOutline = showOutline
        showOutline = currentOutline
    }

    // MARK: - Floating Badges (Hearts, Zzz, Sparkles)

    private func spawnFloatingBadge(text: String, color: NSColor, at position: SCNVector3) {
        let badge = BunnyModelBuilder.makeFloatingBadge(text: text, color: color, size: 0.52)
        badge.position = position
        badge.scale = SCNVector3(0.2, 0.2, 0.2)
        scene.rootNode.addChildNode(badge)

        let popIn = SCNAction.scale(to: 1.0, duration: 0.22)
        popIn.timingMode = .easeOut
        let floatUp = SCNAction.moveBy(x: CGFloat.random(in: -0.22...0.22), y: 1.15, z: 0, duration: 1.25)
        floatUp.timingMode = .easeOut
        let fadeOut = SCNAction.fadeOut(duration: 0.55)
        let waitBeforeFade = SCNAction.wait(duration: 0.70)

        badge.runAction(.sequence([
            .group([popIn, floatUp, .sequence([waitBeforeFade, fadeOut])]),
            .removeFromParentNode()
        ]))
    }
}
