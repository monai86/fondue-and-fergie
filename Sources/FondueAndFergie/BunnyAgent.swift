import AppKit
import SceneKit

enum BunnyState: Equatable {
    case idle
    case hop
    case loaf
    case sleep
    case flop               // นอนแผ่ตะแคงหงายพุง (Bunny Flop!)
    case sploot             // นอนแผ่หมอบยืดขาหลังแบบ Superman
    case stretch            // บิดขี้เกียจแบบกระต่าย!
    case yawn               // หาวกว้างๆ!
    case sneeze             // จาม ฮัดชิ้ว!
    case thump              // ทุบเท้า ตึง!!
    case poop               // อุนจิเม็ดกลมๆ 💩
    case pee                // ฉี่ 💧
    case dig                // ขุดพื้นดุ๊กดิ๊ก
    case groom              // ทำความสะอาดตัวเอง (ล้างหน้า + เช็ดหู!)
    case beg                // ยืน 2 ขาอ้อนหันหน้ามาหาคุณ!
    case binky
    case eat
    case petted
    case carried            // ยกอุ้มแบบกระต่ายจริงๆ
    case footFlick          // ลงพื้นแล้วสะบัดขาหลังงอนๆ
    case chasePartner
    case cuddlePartner
    case mutualGroom        // คลอเคลีย & เลียหัวให้กัน!
    case noseBoop           // ดมจมูกทักทายกัน!
    case circlePartner      // วิ่งวนรอบอีกตัว (อาการติดสัตว์)
    case mountPlay          // อาการติดสัตว์ / ขี่หลังดุ๊กดิ๊ก!
    case piggybackOnPartner // ปีนก่ายหลังเล่นกัน
    case chaseBall
    case chaseBubble
    case chaseLaser
}

final class BunnyAgent {
    let kind: BunnyKind
    var rig: BunnyRig
    var state: BunnyState = .idle

    var position: SIMD2<Float> = .zero
    var heightY: Float = 0
    var yaw: Float = 0
    var targetYaw: Float = 0
    var targetPos: SIMD2<Float>?

    var stateTimer: Float = 0
    var stateDuration: Float = 3.0
    var hopPhase: Float = 0
    var animTime: Float = 0
    var blinkTimer: Float = 2.0
    var isBlinking: Bool = false
    var badgeCooldown: Float = 0
    var petEnergy: Float = 0
    var carryVelocity: SIMD2<Float> = .zero
    var carrySwayRoll: Float = 0
    var carrySwayPitch: Float = 0
    var flopSide: Float = 1.0
    var circleAngle: Float = 0

    // One-shot trigger flags inside multi-phase animations
    private var didFirePhaseEvent: Bool = false
    private var postMealPoopTimer: Float?

    // Smoothly interpolated animation parameters (zero snapping/clipping between poses!)
    private var currentScaleX: Float = 1
    private var currentScaleY: Float = 1
    private var currentScaleZ: Float = 1
    private var currentBodyPitch: Float = 0
    private var currentBodyRoll: Float = 0
    private var currentHeadPitch: Float = 0
    private var currentHeadRoll: Float = 0
    private var currentHeadYaw: Float = 0
    private var currentFrontLegL: Float = 0
    private var currentFrontLegR: Float = 0
    private var currentBackLegL: Float = 0
    private var currentBackLegR: Float = 0
    private var currentLegTuckZ: Float = 0
    var baseScale: Float = 1.0

    var isVisible: Bool = true {
        didSet {
            rig.rootNode.isHidden = !isVisible
            let k = kind
            let v = isVisible
            DispatchQueue.main.async { AppSettings.setVisible(k, v) }
        }
    }

    var currentAccessory: BunnyAccessory = .none {
        didSet {
            applyAccessory(currentAccessory)
            let k = kind
            let a = currentAccessory
            DispatchQueue.main.async { AppSettings.setAccessory(k, a) }
        }
    }

    /// True when the bunny is resting quietly (used by battery saver to lower frame rate).
    var isResting: Bool {
        switch state {
        case .loaf, .sleep, .flop, .sploot, .cuddlePartner: return true
        default: return false
        }
    }

    var isMountedOnPartner: Bool {
        state == .mountPlay || state == .piggybackOnPartner
    }

    // Callbacks
    var onSpawnBadge: ((String, NSColor, SCNVector3) -> Void)?
    var onEatTreatComplete: (() -> Void)?
    var onBoopBall: ((SIMD2<Float>) -> Void)?
    var onPopBubble: ((Int) -> Void)?
    var onSpawnPoop: ((SIMD2<Float>) -> Void)?
    var onSpawnPee: ((SIMD2<Float>) -> Void)?
    var onThumpShockwave: ((SIMD2<Float>) -> Void)?

    init(kind: BunnyKind, startPosition: SIMD2<Float>) {
        self.kind = kind
        self.rig = BunnyModelBuilder.buildBunny(kind: kind)
        self.position = startPosition
        self.yaw = kind == .fondue ? 0.35 : -0.35
        self.targetYaw = self.yaw
        self.blinkTimer = Float.random(in: 1.5...4.5)
        self.stateDuration = Float.random(in: 2.0...4.0)
        syncRootTransform()
    }

    func applyAccessory(_ accessory: BunnyAccessory) {
        for child in rig.accessoryHolder.childNodes {
            child.removeFromParentNode()
        }
        if let node = BunnyModelBuilder.makeAccessoryNode(accessory) {
            rig.accessoryHolder.addChildNode(node)
        }
    }

    func reloadModel(in parentNode: SCNNode) {
        rig.rootNode.removeFromParentNode()
        rig = BunnyModelBuilder.buildBunny(kind: kind)
        rig.rootNode.isHidden = !isVisible
        parentNode.addChildNode(rig.rootNode)
        applyAccessory(currentAccessory)
        syncRootTransform()
    }

    var worldCenterPosition: SCNVector3 {
        SCNVector3(CGFloat(position.x), CGFloat(heightY + 0.52 * baseScale), CGFloat(position.y))
    }

    /// World position directly behind the bunny's tail/rump (for dropping poop pellets or pee puddle!)
    var rumpWorldPosition: SIMD2<Float> {
        let backDir = SIMD2<Float>(-sin(yaw), -cos(yaw))
        return position + backDir * (0.58 * baseScale)
    }

    // MARK: - State Transitions

    func enterState(_ newState: BunnyState, duration: Float? = nil, target: SIMD2<Float>? = nil) {
        state = newState
        stateTimer = 0
        didFirePhaseEvent = false
        if let t = target {
            targetPos = t
        }
        switch newState {
        case .idle:
            stateDuration = duration ?? Float.random(in: 2.0...4.5)
            targetPos = nil
        case .hop:
            stateDuration = duration ?? 8.0
        case .loaf:
            stateDuration = duration ?? Float.random(in: 5.5...10.0)
            targetPos = nil
        case .sleep:
            stateDuration = duration ?? Float.random(in: 9.0...15.0)
            targetPos = nil
        case .flop:
            stateDuration = duration ?? Float.random(in: 10.0...16.0)
            flopSide = Bool.random() ? 1.0 : -1.0
            targetPos = nil
            spawnBadge("zZ", color: NSColor(calibratedRed: 0.56, green: 0.72, blue: 1.0, alpha: 0.95))
        case .sploot:
            stateDuration = duration ?? Float.random(in: 9.0...15.0)
            targetPos = nil
        case .stretch:
            stateDuration = duration ?? 2.8
            targetPos = nil
        case .yawn:
            stateDuration = duration ?? 2.2
            targetPos = nil
            spawnBadge("~", color: NSColor(calibratedRed: 0.98, green: 0.65, blue: 0.72, alpha: 0.95))
        case .sneeze:
            stateDuration = duration ?? 1.65
            targetPos = nil
        case .thump:
            stateDuration = duration ?? 1.25
            targetPos = nil
        case .poop:
            stateDuration = duration ?? 1.85
            targetPos = nil
        case .pee:
            stateDuration = duration ?? 2.4
            targetPos = nil
            spawnBadge("😳", color: NSColor(calibratedRed: 1.0, green: 0.65, blue: 0.65, alpha: 1.0))
        case .dig:
            stateDuration = duration ?? 2.8
            targetPos = nil
        case .groom:
            stateDuration = duration ?? Float.random(in: 3.8...5.6)
            targetPos = nil
        case .beg:
            stateDuration = duration ?? 3.5
            targetPos = nil
            targetYaw = 0
            spawnBadge("✨", color: NSColor(calibratedRed: 1.0, green: 0.72, blue: 0.35, alpha: 1.0))
        case .binky:
            stateDuration = duration ?? 0.95
            targetPos = nil
            spawnBadge("✨", color: NSColor(calibratedRed: 1.0, green: 0.82, blue: 0.25, alpha: 1.0))
        case .eat:
            stateDuration = duration ?? 4.2
        case .petted:
            stateDuration = duration ?? 1.8
            targetPos = nil
            targetYaw = 0
        case .carried:
            stateDuration = 999
            targetPos = nil
            spawnBadge("!", color: NSColor(calibratedRed: 1.0, green: 0.45, blue: 0.42, alpha: 1.0))
        case .footFlick:
            stateDuration = 0.75
            targetPos = nil
            spawnBadge("💢", color: NSColor(calibratedRed: 1.0, green: 0.42, blue: 0.42, alpha: 1.0))
        case .chasePartner:
            stateDuration = duration ?? Float.random(in: 4.5...7.0)
        case .cuddlePartner:
            stateDuration = duration ?? Float.random(in: 6.5...10.5)
        case .mutualGroom:
            stateDuration = duration ?? Float.random(in: 5.5...8.0)
        case .noseBoop:
            stateDuration = duration ?? 3.4
        case .circlePartner:
            stateDuration = duration ?? Float.random(in: 4.0...5.6)
            circleAngle = Float.random(in: 0...(Float.pi * 2))
            spawnBadge("♪", color: NSColor(calibratedRed: 1.0, green: 0.48, blue: 0.70, alpha: 1.0))
        case .mountPlay:
            stateDuration = duration ?? Float.random(in: 3.0...4.2)
            spawnBadge("💕", color: NSColor(calibratedRed: 1.0, green: 0.38, blue: 0.58, alpha: 1.0))
        case .piggybackOnPartner:
            stateDuration = duration ?? Float.random(in: 4.5...6.5)
            spawnBadge("♥", color: NSColor(calibratedRed: 1.0, green: 0.45, blue: 0.62, alpha: 1.0))
        case .chaseBall:
            stateDuration = duration ?? 12.0
        case .chaseBubble:
            stateDuration = duration ?? 8.0
        case .chaseLaser:
            stateDuration = duration ?? 999
        }
    }

    func receivePet(intensity: Float = 1.0, cursorWorld: SIMD2<Float>? = nil, isBrushing: Bool = false) {
        guard state != .carried else { return }
        petEnergy = min(petEnergy + intensity, 3.0)
        if let cursor = cursorWorld {
            let dx = max(-1.2, min(1.2, cursor.x - position.x))
            targetYaw = dx * 0.22
        } else {
            targetYaw = 0
        }
        if state != .petted {
            enterState(.petted, duration: isBrushing ? 2.4 : 1.8)
        } else {
            stateTimer = 0
            stateDuration = max(stateDuration, isBrushing ? 2.4 : 1.8)
        }
        if badgeCooldown <= 0 {
            if isBrushing {
                spawnBadge(Bool.random() ? "✨" : "♥", color: NSColor(calibratedRed: 1.0, green: 0.58, blue: 0.78, alpha: 1.0))
                badgeCooldown = 0.32
            } else {
                spawnBadge("♥", color: NSColor(calibratedRed: 1.0, green: 0.36, blue: 0.56, alpha: 1.0))
                badgeCooldown = 0.42
            }
        }
    }

    func receiveThankYouForCleaning() {
        guard state != .carried else { return }
        targetYaw = 0
        spawnBadge("♥", color: NSColor(calibratedRed: 0.42, green: 0.85, blue: 0.62, alpha: 1.0))
    }

    func triggerBeg() {
        guard state != .carried else { return }
        enterState(.beg, duration: 3.6)
    }

    func triggerBinky() {
        guard state != .carried else { return }
        targetYaw = 0
        enterState(.binky)
    }

    func startCarry() {
        enterState(.carried)
        carryVelocity = .zero
        carrySwayRoll = 0
        carrySwayPitch = 0
        targetYaw = Float.random(in: -0.25...0.25)
    }

    func updateCarry(worldGroundPos: SIMD2<Float>, dt: Float) {
        let clampedDt = max(dt, 0.005)
        let delta = worldGroundPos - position
        carryVelocity = carryVelocity * 0.72 + (delta / clampedDt) * 0.28
        position = worldGroundPos
    }

    func endCarry() {
        // Real rabbit drama: 50% sassy hind-foot flick, 50% dramatic THUMP!
        if Bool.random() {
            enterState(.footFlick)
        } else {
            enterState(.thump)
        }
    }

    private func spawnBadge(_ text: String, color: NSColor) {
        let pos = SCNVector3(
            CGFloat(position.x + Float.random(in: -0.25...0.25)),
            CGFloat(heightY + 1.15 * baseScale),
            CGFloat(position.y + Float.random(in: -0.15...0.15))
        )
        onSpawnBadge?(text, color, pos)
    }

    // MARK: - Main Per-Frame Update

    func update(
        dt: Float,
        bounds: (minX: Float, maxX: Float, minZ: Float, maxZ: Float),
        cursorWorld: SIMD2<Float>?,
        followCursor: Bool,
        isUserAwayLong: Bool,
        treatPos: SIMD2<Float>?,
        treatKind: TreatKind?,
        ballPos: SIMD2<Float>?,
        nearestBubble: (id: Int, pos: SIMD2<Float>)?,
        laserPos: SIMD2<Float>?,
        hasUnattendedMess: Bool,
        partner: BunnyAgent?
    ) {
        guard isVisible else { return }

        animTime += dt
        stateTimer += dt
        badgeCooldown = max(0, badgeCooldown - dt)
        petEnergy = max(0, petEnergy - dt * 0.9)

        // Post-meal digestion timer! Real rabbits drop cute cocoa puffs shortly after munching!
        if let poopCountdown = postMealPoopTimer {
            if poopCountdown - dt <= 0 {
                postMealPoopTimer = nil
                if state == .idle || state == .loaf {
                    enterState(.poop)
                }
            } else {
                postMealPoopTimer = poopCountdown - dt
            }
        }

        // Natural blinking
        blinkTimer -= dt
        if blinkTimer <= 0 {
            if isBlinking {
                isBlinking = false
                blinkTimer = Float.random(in: 2.2...5.2)
            } else {
                isBlinking = true
                blinkTimer = 0.13
            }
        }

        // Priority 1: Laser pointer chase!
        if let laser = laserPos, state != .carried && state != .petted {
            if state != .chaseLaser {
                enterState(.chaseLaser)
            }
            targetPos = clampToBounds(laser, bounds: bounds)
        } else if state == .chaseLaser {
            enterState(.idle, duration: 1.5)
        }

        // Priority 2: Delicious treat — opposite sides so Fondue & Fergie never clip!
        if laserPos == nil, let treat = treatPos, state != .carried && state != .binky && state != .petted {
            let sideOffset: Float = (kind == .fondue) ? -0.82 : 0.82
            let eatSpot = clampToBounds(treat + SIMD2<Float>(sideOffset, 0.10), bounds: bounds)
            let dist = simd_distance(position, eatSpot)
            if dist > 0.35 {
                if state != .hop || targetPos != eatSpot {
                    enterState(.hop, duration: 12.0, target: eatSpot)
                }
            } else if state != .eat {
                enterState(.eat, duration: treatKind?.eatDuration ?? 4.2, target: treat)
            }
        }

        // Priority 3: Bouncy Play Ball!
        if laserPos == nil, treatPos == nil, let ball = ballPos,
           state != .carried && state != .petted && state != .binky && state != .beg {
            if state != .chaseBall {
                enterState(.chaseBall)
            }
            targetPos = ball
        } else if state == .chaseBall && ballPos == nil {
            enterState(.idle, duration: 1.8)
        }

        // Priority 4: Floating Soap Bubbles!
        if laserPos == nil, treatPos == nil, ballPos == nil, let bubble = nearestBubble,
           state != .carried && state != .petted && state != .binky && state != .beg {
            if state != .chaseBubble {
                enterState(.chaseBubble)
            }
            targetPos = clampToBounds(bubble.pos, bounds: bounds)
        } else if state == .chaseBubble && nearestBubble == nil {
            enterState(.idle, duration: 1.5)
        }

        // Priority 5: Follow cursor mode (nicely spaced left/right)
        if followCursor, laserPos == nil, treatPos == nil, ballPos == nil, nearestBubble == nil,
           let cursor = cursorWorld,
           state != .carried && state != .petted && state != .binky && state != .beg {
            let sideX: Float = (kind == .fondue) ? -1.0 : 1.0
            let desired = cursor + SIMD2<Float>(sideX, 0.85)
            let dist = simd_distance(position, desired)
            if dist > 1.15 {
                state = .hop
                targetPos = clampToBounds(desired, bounds: bounds)
            } else if state == .hop {
                enterState(.idle, duration: 2.0)
            }
        }

        // Execute current state logic
        switch state {
        case .idle:
            heightY = lerp(heightY, 0, dt * 10)
            if let cursor = cursorWorld, !isUserAwayLong, simd_distance(position, cursor) < 4.2 {
                let d = cursor - position
                targetYaw = atan2(d.x, d.y)
            } else if let p = partner, p.isVisible, simd_distance(position, p.position) < 4.0 {
                let d = p.position - position
                targetYaw = atan2(d.x, d.y)
            }
            if stateTimer >= stateDuration && !followCursor {
                pickNextAutonomousBehavior(bounds: bounds, partner: partner, isUserAwayLong: isUserAwayLong, hasUnattendedMess: hasUnattendedMess)
            }

        case .hop:
            guard let target = targetPos else {
                enterState(.idle)
                break
            }
            let diff = target - position
            let dist = simd_length(diff)
            if dist < 0.28 || stateTimer >= stateDuration {
                hopPhase = 0
                heightY = 0
                if let treat = treatPos, simd_distance(position, treat) < 1.35 {
                    enterState(.eat, duration: treatKind?.eatDuration ?? 4.2, target: treat)
                } else {
                    enterState(.idle, duration: Float.random(in: 1.2...3.0))
                }
            } else {
                let dir = diff / dist
                targetYaw = atan2(dir.x, dir.y)
                let hopSpeed: Float = (kind == .fergie) ? 3.45 : 2.95
                hopPhase += dt * 7.8
                let cycle = hopPhase.truncatingRemainder(dividingBy: .pi * 2)
                let forwardBoost: Float = (sin(cycle) > 0) ? 1.35 : 0.45
                position += dir * (hopSpeed * forwardBoost * dt)
                position = clampToBounds(position, bounds: bounds)
                heightY = max(0, sin(cycle)) * 0.62
            }

        case .loaf:
            heightY = lerp(heightY, 0, dt * 10)
            if stateTimer >= stateDuration && !followCursor {
                if isUserAwayLong || Float.random(in: 0...1) < 0.45 {
                    let r = Float.random(in: 0...1)
                    if r < 0.42 {
                        enterState(.flop)
                    } else if r < 0.74 {
                        enterState(.sploot)
                    } else {
                        enterState(.sleep)
                    }
                } else {
                    enterState(.stretch)
                }
            }

        case .sleep:
            heightY = lerp(heightY, 0, dt * 10)
            if badgeCooldown <= 0 {
                spawnBadge("zZ", color: NSColor(calibratedRed: 0.56, green: 0.72, blue: 1.0, alpha: 0.95))
                badgeCooldown = 2.4
            }
            if stateTimer >= stateDuration && !followCursor {
                enterState(Bool.random() ? .stretch : .yawn)
            }

        case .flop:
            // Smooth cozy side-profile flop! Bunny rolls so its cute sleeping face & soft paws face gently toward you!
            targetYaw = flopSide > 0 ? -1.12 : 1.12
            let flopJump = stateTimer < 0.20 ? sin((stateTimer / 0.20) * .pi) * 0.14 : 0
            heightY = lerp(heightY, flopJump, dt * 14)
            if badgeCooldown <= 0 && stateTimer > 1.2 {
                spawnBadge("zZ", color: NSColor(calibratedRed: 0.62, green: 0.76, blue: 1.0, alpha: 0.90))
                badgeCooldown = 2.8
            }
            if stateTimer >= stateDuration && !followCursor {
                enterState(.stretch)
            }

        case .sploot:
            heightY = lerp(heightY, 0, dt * 10)
            if badgeCooldown <= 0 && isUserAwayLong {
                spawnBadge("zZ", color: NSColor(calibratedRed: 0.66, green: 0.80, blue: 1.0, alpha: 0.85))
                badgeCooldown = 3.2
            }
            if stateTimer >= stateDuration && !followCursor {
                enterState(.yawn)
            }

        case .stretch:
            heightY = lerp(heightY, 0, dt * 10)
            if stateTimer >= stateDuration {
                if Float.random(in: 0...1) < 0.65 {
                    enterState(.yawn)
                } else {
                    enterState(.idle, duration: 2.0)
                }
            }

        case .yawn:
            heightY = lerp(heightY, 0, dt * 10)
            if stateTimer >= stateDuration {
                enterState(.idle, duration: 2.0)
            }

        case .sneeze:
            // Phase 2 sneeze recoil pop at t = 0.45s!
            if stateTimer >= 0.45 && !didFirePhaseEvent {
                didFirePhaseEvent = true
                spawnBadge("💨", color: NSColor(calibratedRed: 0.72, green: 0.88, blue: 1.0, alpha: 1.0))
                // Tiny recoil back step
                let backDir = SIMD2<Float>(-sin(yaw), -cos(yaw))
                position = clampToBounds(position + backDir * 0.18, bounds: bounds)
            }
            if stateTimer >= 0.45 && stateTimer < 0.75 {
                let p = (stateTimer - 0.45) / 0.30
                heightY = sin(p * .pi) * 0.32
            } else {
                heightY = lerp(heightY, 0, dt * 12)
            }
            if stateTimer >= stateDuration {
                enterState(.idle, duration: 1.8)
            }

        case .thump:
            // Dramatic rabbit hind-foot SLAM at t = 0.40s!
            if stateTimer < 0.40 {
                let p = stateTimer / 0.40
                heightY = sin(p * .pi * 0.5) * 0.28
            } else if stateTimer < 0.52 {
                heightY = lerp(heightY, 0, dt * 35)
                if !didFirePhaseEvent {
                    didFirePhaseEvent = true
                    onThumpShockwave?(position)
                    spawnBadge("💢", color: NSColor(calibratedRed: 1.0, green: 0.35, blue: 0.35, alpha: 1.0))
                }
            } else {
                heightY = lerp(heightY, 0, dt * 15)
            }
            if stateTimer >= stateDuration {
                enterState(.idle, duration: 1.6)
            }

        case .poop:
            heightY = lerp(heightY, 0, dt * 10)
            if stateTimer >= 0.85 && !didFirePhaseEvent {
                didFirePhaseEvent = true
                onSpawnPoop?(rumpWorldPosition)
                spawnBadge("💩", color: NSColor(calibratedRed: 0.55, green: 0.38, blue: 0.24, alpha: 1.0))
            }
            if stateTimer >= stateDuration {
                // Hop casually 1 step away from the pellets
                let fwd = SIMD2<Float>(sin(yaw), cos(yaw))
                let away = clampToBounds(position + fwd * 1.4, bounds: bounds)
                enterState(.hop, duration: 1.8, target: away)
            }

        case .pee:
            heightY = lerp(heightY, 0, dt * 10)
            if stateTimer >= 1.15 && !didFirePhaseEvent {
                didFirePhaseEvent = true
                onSpawnPee?(rumpWorldPosition)
                spawnBadge("💧", color: NSColor(calibratedRed: 0.98, green: 0.82, blue: 0.28, alpha: 1.0))
            }
            if stateTimer >= stateDuration {
                let fwd = SIMD2<Float>(sin(yaw), cos(yaw))
                let away = clampToBounds(position + fwd * 1.7, bounds: bounds)
                enterState(.hop, duration: 2.0, target: away)
            }

        case .dig:
            heightY = lerp(heightY, 0, dt * 10)
            if badgeCooldown <= 0 {
                spawnBadge("💨", color: NSColor(calibratedRed: 0.82, green: 0.78, blue: 0.74, alpha: 0.90))
                badgeCooldown = 0.75
            }
            if stateTimer >= stateDuration {
                enterState(.idle, duration: 1.8)
            }

        case .groom:
            heightY = lerp(heightY, 0, dt * 10)
            if stateTimer >= stateDuration && !followCursor {
                pickNextAutonomousBehavior(bounds: bounds, partner: partner, isUserAwayLong: isUserAwayLong, hasUnattendedMess: hasUnattendedMess)
            }

        case .beg:
            heightY = lerp(heightY, 0, dt * 10)
            targetYaw = 0
            if badgeCooldown <= 0 {
                spawnBadge("♥", color: NSColor(calibratedRed: 1.0, green: 0.50, blue: 0.68, alpha: 1.0))
                badgeCooldown = 1.2
            }
            if stateTimer >= stateDuration {
                enterState(.idle, duration: 1.6)
            }

        case .binky:
            let progress = min(stateTimer / stateDuration, 1.0)
            heightY = sin(progress * .pi) * 1.75
            if progress >= 1.0 {
                heightY = 0
                enterState(.idle, duration: 1.6)
            }

        case .eat:
            heightY = lerp(heightY, 0, dt * 10)
            if let treat = treatPos {
                let d = treat - position
                targetYaw = atan2(d.x, d.y)
            }
            if badgeCooldown <= 0 {
                spawnBadge("♥", color: NSColor(calibratedRed: 1.0, green: 0.45, blue: 0.42, alpha: 1.0))
                badgeCooldown = 1.2
            }
            if stateTimer >= stateDuration || treatPos == nil {
                onEatTreatComplete?()
                // Schedule cute post-meal cocoa puffs ~9–15 seconds later!
                postMealPoopTimer = Float.random(in: 9.0...15.0)
                enterState(.binky)
            }

        case .petted:
            heightY = lerp(heightY, 0, dt * 10)
            if let cursor = cursorWorld {
                let dx = max(-1.2, min(1.2, cursor.x - position.x))
                targetYaw = dx * 0.22
            } else {
                targetYaw = 0
            }
            if stateTimer >= stateDuration {
                enterState(.loaf, duration: 4.5)
            }

        case .carried:
            heightY = lerp(heightY, 1.15, dt * 12)
            let targetSwayRoll = max(-0.48, min(0.48, -carryVelocity.x * 0.042))
            let targetSwayPitch = max(-0.28, min(0.28, carryVelocity.y * 0.032))
            carrySwayRoll = lerp(carrySwayRoll, targetSwayRoll, dt * 8)
            carrySwayPitch = lerp(carrySwayPitch, targetSwayPitch, dt * 8)
            carryVelocity *= pow(0.08, dt)

        case .footFlick:
            let p = min(stateTimer / stateDuration, 1.0)
            heightY = sin(p * .pi) * 0.50
            let fwd = SIMD2<Float>(sin(yaw), cos(yaw))
            position = clampToBounds(position + fwd * (1.8 * dt), bounds: bounds)
            if p >= 1.0 {
                heightY = 0
                enterState(.idle, duration: 2.0)
            }

        case .chasePartner:
            guard let p = partner, p.isVisible else {
                enterState(.idle)
                break
            }
            let diff = p.position - position
            let dist = simd_length(diff)
            if dist < 1.45 || stateTimer >= stateDuration {
                hopPhase = 0
                heightY = 0
                let roll = Float.random(in: 0...1)
                if roll < 0.30 {
                    enterState(.mutualGroom)
                } else if roll < 0.55 {
                    enterState(.noseBoop)
                } else if roll < 0.80 && (p.state == .loaf || p.state == .idle || p.state == .sploot) {
                    enterState(.circlePartner)
                } else {
                    enterState(.cuddlePartner)
                }
            } else {
                let dir = diff / dist
                targetYaw = atan2(dir.x, dir.y)
                hopPhase += dt * 8.6
                let cycle = hopPhase.truncatingRemainder(dividingBy: .pi * 2)
                let boost: Float = (sin(cycle) > 0) ? 1.45 : 0.5
                position += dir * (3.6 * boost * dt)
                position = clampToBounds(position, bounds: bounds)
                heightY = max(0, sin(cycle)) * 0.70
            }

        case .cuddlePartner:
            guard let p = partner, p.isVisible else {
                enterState(.loaf)
                break
            }
            // Snuggle cleanly side-by-side (zero overlap!)
            let sideVec = SIMD2<Float>(cos(p.yaw), -sin(p.yaw)) * (kind == .fondue ? -1.18 : 1.18)
            let cuddleSpot = clampToBounds(p.position + sideVec, bounds: bounds)
            let dist = simd_distance(position, cuddleSpot)
            if dist > 0.35 {
                let dir = simd_normalize(cuddleSpot - position)
                targetYaw = atan2(dir.x, dir.y)
                hopPhase += dt * 7.2
                let cycle = hopPhase.truncatingRemainder(dividingBy: .pi * 2)
                position += dir * (2.6 * dt)
                heightY = max(0, sin(cycle)) * 0.42
            } else {
                heightY = lerp(heightY, 0, dt * 10)
                // Align nicely beside partner looking slightly cozy
                targetYaw = p.yaw
                if badgeCooldown <= 0 {
                    spawnBadge("♥", color: NSColor(calibratedRed: 1.0, green: 0.45, blue: 0.65, alpha: 0.95))
                    badgeCooldown = 2.6
                }
            }
            if stateTimer >= stateDuration {
                enterState(.idle, duration: 2.0)
            }

        case .mutualGroom:
            // Sweet lifelike mutual grooming: approaches partner's cheek/forehead cleanly & licks their head!
            guard let p = partner, p.isVisible, p.state != .carried else {
                enterState(.idle)
                break
            }
            let pFwd = SIMD2<Float>(sin(p.yaw), cos(p.yaw))
            let groomSpot = clampToBounds(p.position + pFwd * (1.28 * p.baseScale), bounds: bounds)
            let dist = simd_distance(position, groomSpot)
            if dist > 0.38 {
                let dir = simd_normalize(groomSpot - position)
                targetYaw = atan2(dir.x, dir.y)
                hopPhase += dt * 7.5
                let cycle = hopPhase.truncatingRemainder(dividingBy: .pi * 2)
                position += dir * (2.8 * dt)
                heightY = max(0, sin(cycle)) * 0.42
            } else {
                heightY = lerp(heightY, 0, dt * 10)
                let d = p.position - position
                targetYaw = atan2(d.x, d.y)
                // Partner melts blissfully in loaf while being groomed!
                if p.state == .idle || p.state == .hop {
                    p.enterState(.loaf, duration: 5.5)
                }
                if badgeCooldown <= 0 {
                    spawnBadge("♥", color: NSColor(calibratedRed: 1.0, green: 0.50, blue: 0.72, alpha: 1.0))
                    badgeCooldown = 1.6
                }
            }
            if stateTimer >= stateDuration {
                enterState(.cuddlePartner, duration: 5.0)
            }

        case .noseBoop:
            // Both face each other nose-to-nose at exact non-overlapping kissing distance!
            guard let p = partner, p.isVisible, p.state != .carried else {
                enterState(.idle)
                break
            }
            let diff = p.position - position
            let dist = simd_length(diff)
            if dist > 1.38 {
                let dir = diff / dist
                targetYaw = atan2(dir.x, dir.y)
                hopPhase += dt * 7.4
                let cycle = hopPhase.truncatingRemainder(dividingBy: .pi * 2)
                position += dir * (2.6 * dt)
                heightY = max(0, sin(cycle)) * 0.42
            } else {
                heightY = lerp(heightY, 0, dt * 10)
                targetYaw = atan2(diff.x, diff.y)
                if badgeCooldown <= 0 {
                    spawnBadge("💕", color: NSColor(calibratedRed: 1.0, green: 0.46, blue: 0.68, alpha: 1.0))
                    badgeCooldown = 1.5
                }
            }
            if stateTimer >= stateDuration {
                enterState(.idle, duration: 2.0)
            }

        case .circlePartner:
            guard let p = partner, p.isVisible, p.state != .carried else {
                enterState(.idle)
                break
            }
            circleAngle += dt * 3.6
            let radius: Float = 1.55
            let desired = clampToBounds(
                p.position + SIMD2<Float>(cos(circleAngle) * radius, sin(circleAngle) * radius),
                bounds: bounds
            )
            let diff = desired - position
            let dist = simd_length(diff)
            if dist > 0.05 {
                let dir = diff / dist
                targetYaw = atan2(dir.x, dir.y)
                position = clampToBounds(position + dir * min(dist, 4.8 * dt), bounds: bounds)
            }
            hopPhase += dt * 11.0
            let cycle = hopPhase.truncatingRemainder(dividingBy: .pi * 2)
            heightY = max(0, sin(cycle)) * 0.52

            if badgeCooldown <= 0 {
                spawnBadge(Bool.random() ? "💕" : "♪", color: NSColor(calibratedRed: 1.0, green: 0.42, blue: 0.64, alpha: 1.0))
                badgeCooldown = 1.15
            }
            if stateTimer >= stateDuration {
                if !p.isMountedOnPartner && p.state != .carried {
                    p.enterState(.loaf, duration: 4.5)
                    enterState(.mountPlay)
                } else {
                    enterState(.idle, duration: 2.0)
                }
            }

        case .mountPlay:
            guard let p = partner, p.isVisible, p.state != .carried else {
                enterState(.idle)
                break
            }
            let backDir = SIMD2<Float>(-sin(p.yaw), -cos(p.yaw))
            let mountSpot = p.position + backDir * (0.44 * p.baseScale)
            position = SIMD2<Float>(lerp(position.x, mountSpot.x, dt * 10), lerp(position.y, mountSpot.y, dt * 10))
            heightY = lerp(heightY, 0.54 * p.baseScale, dt * 10)
            targetYaw = p.yaw

            if badgeCooldown <= 0 {
                spawnBadge(Bool.random() ? "💕" : "💦", color: NSColor(calibratedRed: 1.0, green: 0.44, blue: 0.62, alpha: 1.0))
                badgeCooldown = 0.95
            }
            if stateTimer >= stateDuration {
                // Bottom bunny gets grumpy and THUMPS its foot!
                let escapeDir = SIMD2<Float>(sin(p.yaw), cos(p.yaw))
                p.enterState(.thump)
                let hopOff = clampToBounds(p.position - escapeDir * 1.6, bounds: bounds)
                enterState(.hop, duration: 1.4, target: hopOff)
            }

        case .piggybackOnPartner:
            guard let p = partner, p.isVisible, p.state != .carried else {
                enterState(.idle)
                break
            }
            let desiredPos = p.position + SIMD2<Float>(0, -0.04)
            position = SIMD2<Float>(lerp(position.x, desiredPos.x, dt * 8), lerp(position.y, desiredPos.y, dt * 8))
            heightY = lerp(heightY, 0.72 * p.baseScale, dt * 8)
            targetYaw = p.yaw + 0.25
            if stateTimer >= stateDuration {
                let hopOff = p.position + SIMD2<Float>(1.5, 0.4)
                enterState(.hop, duration: 1.5, target: clampToBounds(hopOff, bounds: bounds))
            }

        case .chaseBall:
            guard let ball = ballPos else {
                enterState(.idle)
                break
            }
            let diff = ball - position
            let dist = simd_length(diff)
            if dist < 0.72 {
                let kickDir = dist > 0.01 ? (diff / dist) : SIMD2<Float>(Float.random(in: -1...1), Float.random(in: -1...1))
                let randomSpin = SIMD2<Float>(Float.random(in: -0.4...0.4), Float.random(in: -0.4...0.4))
                let impulse = simd_normalize(kickDir + randomSpin) * Float.random(in: 5.5...8.2)
                onBoopBall?(impulse)
                if badgeCooldown <= 0 {
                    spawnBadge("✨", color: NSColor(calibratedRed: 1.0, green: 0.68, blue: 0.78, alpha: 1.0))
                    badgeCooldown = 0.7
                }
                heightY = 0.35
            } else {
                let dir = diff / dist
                targetYaw = atan2(dir.x, dir.y)
                let speed: Float = (kind == .fergie) ? 4.2 : 3.7
                hopPhase += dt * 9.2
                let cycle = hopPhase.truncatingRemainder(dividingBy: .pi * 2)
                let boost: Float = (sin(cycle) > 0) ? 1.4 : 0.5
                position += dir * (speed * boost * dt)
                position = clampToBounds(position, bounds: bounds)
                heightY = max(0, sin(cycle)) * 0.70
            }

        case .chaseBubble:
            guard let bubble = nearestBubble else {
                enterState(.idle)
                break
            }
            let diff = bubble.pos - position
            let dist = simd_length(diff)
            if dist < 0.85 {
                onPopBubble?(bubble.id)
                enterState(.binky, duration: 0.75)
            } else {
                let dir = diff / dist
                targetYaw = atan2(dir.x, dir.y)
                hopPhase += dt * 8.8
                let cycle = hopPhase.truncatingRemainder(dividingBy: .pi * 2)
                position += dir * (3.8 * dt)
                position = clampToBounds(position, bounds: bounds)
                heightY = max(0, sin(cycle)) * 0.68
            }

        case .chaseLaser:
            guard let laser = laserPos else {
                enterState(.idle)
                break
            }
            let offset: Float = (kind == .fondue) ? -0.78 : 0.78
            let aim = laser + SIMD2<Float>(offset, 0)
            let diff = aim - position
            let dist = simd_length(diff)
            if dist > 0.35 {
                let dir = diff / dist
                targetYaw = atan2(dir.x, dir.y)
                let speed: Float = (kind == .fergie) ? 4.8 : 4.2
                hopPhase += dt * 10.5
                let cycle = hopPhase.truncatingRemainder(dividingBy: .pi * 2)
                let boost: Float = (sin(cycle) > 0) ? 1.45 : 0.55
                position += dir * (speed * boost * dt)
                position = clampToBounds(position, bounds: bounds)
                heightY = max(0, sin(cycle)) * 0.74
            } else {
                heightY = abs(sin(animTime * 12.0)) * 0.25
                if badgeCooldown <= 0 {
                    spawnBadge("!", color: NSColor(calibratedRed: 1.0, green: 0.28, blue: 0.45, alpha: 1.0))
                    badgeCooldown = 1.4
                }
            }
        }

        let turnSpeed: Float = (state == .petted || state == .beg) ? 12.0 : 7.5
        yaw = lerpAngle(yaw, targetYaw, min(1.0, dt * turnSpeed))

        applyRigAnimation(dt: dt)
        syncRootTransform()
    }

    private func pickNextAutonomousBehavior(
        bounds: (minX: Float, maxX: Float, minZ: Float, maxZ: Float),
        partner: BunnyAgent?,
        isUserAwayLong: Bool,
        hasUnattendedMess: Bool
    ) {
        let roll = Float.random(in: 0...1)

        // Occasional grumpy thump if the floor has messes waiting to be swept!
        if hasUnattendedMess && roll < 0.09 {
            enterState(.thump)
            return
        }

        // Lazy relaxed behaviors when user hasn't interacted for a while
        if isUserAwayLong {
            if roll < 0.24 {
                enterState(.flop)
            } else if roll < 0.44 {
                enterState(.sploot)
            } else if roll < 0.56 {
                enterState(.stretch)
            } else if roll < 0.65 {
                enterState(.yawn)
            } else if roll < 0.74 {
                enterState(.groom)
            } else if roll < 0.80 {
                enterState(.sneeze)
            } else if roll < 0.86 {
                enterState(Float.random(in: 0...1) < 0.70 ? .poop : .pee)
            } else if roll < 0.94, let p = partner, p.isVisible, !p.isMountedOnPartner {
                enterState(Bool.random() ? .mutualGroom : .cuddlePartner)
            } else {
                let rx = Float.random(in: bounds.minX...bounds.maxX)
                let rz = Float.random(in: bounds.minZ...bounds.maxZ)
                enterState(.hop, duration: 8.0, target: SIMD2<Float>(rx, rz))
            }
            return
        }

        // Active lifelike bunny day!
        if roll < 0.26 {
            let rx = Float.random(in: bounds.minX...bounds.maxX)
            let rz = Float.random(in: bounds.minZ...bounds.maxZ)
            enterState(.hop, duration: 9.0, target: SIMD2<Float>(rx, rz))
        } else if roll < 0.35 {
            enterState(.loaf)
        } else if roll < 0.44 {
            enterState(.groom)
        } else if roll < 0.50 {
            enterState(.dig)
        } else if roll < 0.56 {
            enterState(.stretch)
        } else if roll < 0.61 {
            enterState(.yawn)
        } else if roll < 0.66 {
            enterState(.sneeze)
        } else if roll < 0.70 {
            enterState(.thump)
        } else if roll < 0.76 {
            enterState(Float.random(in: 0...1) < 0.72 ? .poop : .pee)
        } else if roll < 0.82 {
            enterState(.binky)
        } else if roll < 0.96, let p = partner, p.isVisible, !p.isMountedOnPartner {
            let social = Float.random(in: 0...1)
            if social < 0.25 {
                enterState(.mutualGroom)
            } else if social < 0.45 {
                enterState(.noseBoop)
            } else if social < 0.68 {
                enterState(.circlePartner)
            } else if social < 0.85 {
                enterState(.chasePartner)
            } else {
                enterState(.cuddlePartner)
            }
        } else {
            enterState(Bool.random() ? .flop : .sploot)
        }
    }

    // MARK: - Smooth Anatomically-Safe Procedural Rig Animation

    private func applyRigAnimation(dt: Float) {
        let t = animTime

        var sx: Float = 1.0
        var sy: Float = 1.0
        var sz: Float = 1.0
        var bodyPitch: Float = 0
        var bodyRoll: Float = 0
        var bodySpinY: Float = 0

        var headPitch: Float = 0
        var headYaw: Float = 0
        var headRoll: Float = 0

        var frontLegL: Float = 0
        var frontLegR: Float = 0
        var backLegL: Float = 0
        var backLegR: Float = 0
        var legTuckZ: Float = 0

        var earBounceX: Float = 0
        var earBounceZ: Float = 0
        var eyesClosed = isBlinking
        var yawnOpenAmount: Float = 0

        switch state {
        case .idle:
            let breath = sin(t * 2.8) * 0.022
            sx = 1 + breath
            sy = 1 - breath * 0.5
            sz = 1 + breath
            headRoll = sin(t * 1.1) * 0.05
            earBounceZ = sin(t * 2.2) * 0.04

        case .hop, .chasePartner, .chaseBall, .chaseBubble, .chaseLaser, .circlePartner:
            let cycle = hopPhase.truncatingRemainder(dividingBy: .pi * 2)
            let air = max(0, sin(cycle))
            let crouch = max(0, -sin(cycle))
            sx = 1.0 - air * 0.06 + crouch * 0.09
            sy = 1.0 + air * 0.11 - crouch * 0.11
            sz = 1.0 + air * 0.09 - crouch * 0.05
            bodyPitch = -air * 0.20 + crouch * 0.10
            frontLegL = -air * 0.55
            frontLegR = -air * 0.55
            backLegL = air * 0.78
            backLegR = air * 0.78
            earBounceZ = air * 0.44
            earBounceX = -air * 0.14

        case .loaf, .cuddlePartner:
            let breath = sin(t * 2.1) * 0.025
            sx = 1.12 + breath
            sy = 0.86 - breath * 0.45
            sz = 1.06 + breath
            legTuckZ = 0.09 // Cleanly tucked inside belly, never poking through back!
            headPitch = 0.05
            earBounceZ = -0.05

        case .sleep:
            let breath = sin(t * 1.4) * 0.030
            sx = 1.15 + breath
            sy = 0.82 - breath * 0.5
            sz = 1.09 + breath
            legTuckZ = 0.10
            headPitch = 0.15
            eyesClosed = true
            earBounceZ = -0.08

        case .flop:
            // Cozy natural Bunny Flop: torso rests flush on its side, cheek nestled softly down, paws relaxed together!
            let breath = sin(t * 1.4) * 0.025
            sx = 1.04 + breath
            sy = 0.95 - breath * 0.4
            sz = 1.08 + breath
            bodyRoll = flopSide * 1.14 // Cozy 65° side-flop showing cute sleeping face & paws!
            bodyPitch = 0.04
            headPitch = 0.12
            headRoll = -flopSide * 0.26 // Cheek nestles gently down onto the desktop!
            headYaw = flopSide * 0.14
            frontLegL = -0.34
            frontLegR = -0.24
            backLegL = 0.22
            backLegR = 0.34
            earBounceZ = -0.14
            earBounceX = 0.12
            eyesClosed = true

        case .sploot:
            // Clean natural Superman sprawl — hind feet extend back cleanly without clipping haunches!
            let breath = sin(t * 1.6) * 0.024
            sx = 1.13 + breath
            sy = 0.76 - breath * 0.4
            sz = 1.18 + breath
            headPitch = 0.10
            frontLegL = -0.88
            frontLegR = -0.88
            backLegL = 0.96
            backLegR = 0.96
            earBounceZ = -0.12
            eyesClosed = (stateTimer > 2.4)

        case .stretch:
            let p = min(stateTimer / stateDuration, 1.0)
            if p < 0.55 {
                // Phase 1: Front chest drops low, front paws extend forward, rump lifts!
                let k = sin((p / 0.55) * .pi)
                bodyPitch = 0.25 * k
                sx = 1.0 - 0.07 * k
                sy = 1.0 - 0.06 * k
                sz = 1.0 + 0.20 * k
                headPitch = -0.26 * k
                frontLegL = -0.92 * k
                frontLegR = -0.92 * k
                backLegL = 0.25 * k
                backLegR = 0.25 * k
                earBounceX = 0.26 * k
                eyesClosed = (k > 0.5)
            } else {
                // Phase 2: Shifts weight forward, extends hind feet gracefully!
                let k = sin(((p - 0.55) / 0.45) * .pi)
                bodyPitch = -0.14 * k
                sx = 1.0 - 0.06 * k
                sy = 1.0 + 0.04 * k
                sz = 1.0 + 0.16 * k
                headPitch = -0.12 * k
                frontLegL = -0.35 * k
                frontLegR = -0.35 * k
                backLegL = 0.92 * k
                backLegR = 0.92 * k
                earBounceZ = 0.18 * k
            }

        case .yawn:
            let p = min(stateTimer / stateDuration, 1.0)
            let k = sin(p * .pi)
            yawnOpenAmount = k
            bodyPitch = -0.12 * k
            headPitch = -0.28 * k
            sx = 1.02
            sy = 1.0 + 0.05 * k
            sz = 1.0 + 0.08 * k
            frontLegL = -0.58 * k
            frontLegR = -0.58 * k
            earBounceX = 0.34 * k
            earBounceZ = -0.15 * k
            eyesClosed = (k > 0.22)

        case .sneeze:
            // Phase 1: Inhale & scrunch; Phase 2: ACHU snap; Phase 3: cute paw nose-wipe!
            if stateTimer < 0.45 {
                let k = stateTimer / 0.45
                headPitch = -0.22 * k
                sx = 1.0 + 0.06 * k
                sy = 1.0 + 0.05 * k
                eyesClosed = true
                earBounceX = 0.22 * k
            } else if stateTimer < 0.78 {
                let k = sin(((stateTimer - 0.45) / 0.33) * .pi)
                bodyPitch = 0.22 * k
                headPitch = 0.32 * k
                sx = 0.94
                sy = 1.08
                earBounceZ = 0.48 * k
                eyesClosed = true
            } else {
                // Cute nose wipe with front paws!
                bodyPitch = -0.22
                headPitch = 0.16
                frontLegL = -0.88 + sin(t * 16.0) * 0.25
                frontLegR = -0.88 - sin(t * 16.0) * 0.25
            }

        case .thump:
            if stateTimer < 0.40 {
                // Alert wind-up lifting hind feet!
                let k = stateTimer / 0.40
                bodyPitch = -0.26 * k
                headPitch = -0.12 * k
                backLegL = -0.35 * k
                backLegR = -0.35 * k
                earBounceZ = 0.38 * k
            } else if stateTimer < 0.56 {
                // SLAM down!
                bodyPitch = 0.12
                sx = 1.12
                sy = 0.86
                backLegL = 0.15
                backLegR = 0.15
                earBounceZ = 0.50
            } else {
                // Indignant alert rabbit stance!
                headYaw = 0.24
                earBounceZ = 0.22
            }

        case .poop:
            // Cute subtle squat & tail lift!
            let k = sin(min(stateTimer / stateDuration, 1.0) * .pi)
            bodyPitch = -0.14 * k
            sx = 1.06 * k + (1 - k)
            sy = 0.92 * k + (1 - k)
            headPitch = 0.08 * k
            earBounceZ = -0.10 * k

        case .pee:
            // Classic rabbit backing-up & lifting rump slightly with shy expression!
            let k = sin(min(stateTimer / stateDuration, 1.0) * .pi)
            bodyPitch = 0.16 * k
            headPitch = -0.10 * k
            backLegL = 0.22 * k
            backLegR = 0.22 * k
            earBounceZ = 0.15 * k

        case .dig:
            // Rapid alternating front-paw carpet digging!
            bodyPitch = 0.16
            headPitch = 0.18
            frontLegL = -0.55 + sin(t * 22.0) * 0.38
            frontLegR = -0.55 - sin(t * 22.0) * 0.38
            earBounceZ = 0.12 + abs(sin(t * 11.0)) * 0.10

        case .groom:
            // Two-part realistic bunny bath: Phase 1 wash face, Phase 2 tilt head & wash ear!
            let p = stateTimer / max(stateDuration, 0.1)
            if p < 0.55 {
                bodyPitch = -0.34
                headPitch = 0.20 + sin(t * 10.0) * 0.10
                headRoll = sin(t * 5.0) * 0.12
                frontLegL = -0.95 + sin(t * 13.0) * 0.26
                frontLegR = -0.95 + cos(t * 13.0) * 0.26
            } else {
                // Ear-washing tilt!
                bodyPitch = -0.28
                headPitch = 0.16
                headRoll = 0.36 + sin(t * 9.0) * 0.08
                frontLegL = -0.92 + sin(t * 12.0) * 0.22
                frontLegR = -0.45
                earBounceZ = -0.25
            }
            sx = 0.97
            sy = 1.06
            sz = 0.96

        case .beg:
            bodyPitch = -0.44
            headPitch = 0.26 + sin(t * 4.5) * 0.05
            headRoll = sin(t * 3.8) * 0.14
            frontLegL = -0.78 + sin(t * 12.0) * 0.30
            frontLegR = -0.78 - sin(t * 12.0) * 0.30
            earBounceZ = 0.15 + sin(t * 6.0) * 0.08
            sx = 0.95
            sy = 1.09
            sz = 0.96

        case .binky:
            let p = min(stateTimer / stateDuration, 1.0)
            let air = sin(p * .pi)
            sx = 0.93
            sy = 1.13
            sz = 1.05
            bodySpinY = p * .pi * 2.0
            bodyRoll = sin(p * .pi * 2.0) * 0.38
            frontLegL = -air * 0.72
            frontLegR = -air * 0.48
            backLegL = air * 0.92
            backLegR = air * 0.72
            earBounceZ = air * 0.65

        case .eat:
            headPitch = 0.32 + abs(sin(t * 11.0)) * 0.12
            sx = 1.03
            sy = 0.95
            sz = 1.02
            earBounceZ = sin(t * 11.0) * 0.07

        case .petted:
            let purr = sin(t * 15.0) * 0.012
            sx = 1.14 + purr
            sy = 0.82 - purr
            sz = 1.08
            headPitch = -0.18
            headRoll = sin(t * 4.5) * 0.10
            earBounceZ = 0.12 + sin(t * 7.0) * 0.07
            eyesClosed = true
            legTuckZ = 0.09

        case .carried:
            sx = 0.91
            sy = 1.11
            sz = 0.95
            bodyPitch = -0.44 + carrySwayPitch
            bodyRoll = carrySwayRoll
            headPitch = 0.24
            headRoll = -carrySwayRoll * 0.45
            let kickIntensity: Float = (stateTimer < 1.4 ? 1.0 : 0.22) + min(0.75, simd_length(carryVelocity) * 0.07)
            frontLegL = -0.38 + sin(t * 14.0) * 0.20 * kickIntensity
            frontLegR = -0.38 - sin(t * 14.0) * 0.20 * kickIntensity
            backLegL = 0.62 + sin(t * 22.0) * 0.42 * kickIntensity
            backLegR = 0.62 - sin(t * 22.0) * 0.42 * kickIntensity
            earBounceZ = -0.22 + sin(t * 9.0) * 0.08
            eyesClosed = false

        case .footFlick:
            let p = min(stateTimer / stateDuration, 1.0)
            let air = sin(p * .pi)
            bodyPitch = -0.16 * air
            backLegL = 0.95 * air + sin(t * 30.0) * 0.25 * air
            backLegR = 0.95 * air - sin(t * 30.0) * 0.25 * air
            earBounceZ = 0.38 * air

        case .mutualGroom:
            // Sweet gentle head-bobbing licks toward partner's forehead!
            headPitch = 0.24 + sin(t * 8.5) * 0.12
            headRoll = sin(t * 4.2) * 0.08
            sx = 1.03
            sy = 0.96
            earBounceZ = sin(t * 8.5) * 0.06

        case .noseBoop:
            // Leaning nose gently forward sniffing partner!
            headPitch = -0.06 + sin(t * 10.0) * 0.05
            sz = 1.05
            earBounceZ = 0.12 + sin(t * 8.0) * 0.06

        case .mountPlay:
            let wiggle = sin(t * 22.0)
            bodyPitch = -0.36 + wiggle * 0.11
            headPitch = 0.20
            frontLegL = -0.78
            frontLegR = -0.78
            backLegL = 0.28 + wiggle * 0.20
            backLegR = 0.28 - wiggle * 0.20
            earBounceZ = 0.24 + abs(wiggle) * 0.18
            sx = 0.97
            sy = 1.03
            sz = 1.01

        case .piggybackOnPartner:
            let breath = sin(t * 2.5) * 0.02
            sx = 1.07 + breath
            sy = 0.90 - breath
            sz = 1.03
            headPitch = 0.10
            headYaw = sin(t * 1.6) * 0.20
            legTuckZ = 0.08
        }

        // Smooth interpolation across ALL bones so transitions are silky-smooth!
        let k = min(1.0, dt * 11.0)
        currentScaleX = lerp(currentScaleX, sx, k)
        currentScaleY = lerp(currentScaleY, sy, k)
        currentScaleZ = lerp(currentScaleZ, sz, k)
        currentBodyPitch = lerp(currentBodyPitch, bodyPitch, k)
        currentBodyRoll = lerp(currentBodyRoll, bodyRoll, min(1.0, dt * 9.0))
        currentHeadPitch = lerp(currentHeadPitch, headPitch, k)
        currentHeadRoll = lerp(currentHeadRoll, headRoll, k)
        currentHeadYaw = lerp(currentHeadYaw, headYaw, k)
        currentFrontLegL = lerp(currentFrontLegL, frontLegL, min(1.0, dt * 14.0))
        currentFrontLegR = lerp(currentFrontLegR, frontLegR, min(1.0, dt * 14.0))
        currentBackLegL = lerp(currentBackLegL, backLegL, min(1.0, dt * 14.0))
        currentBackLegR = lerp(currentBackLegR, backLegR, min(1.0, dt * 14.0))
        currentLegTuckZ = lerp(currentLegTuckZ, legTuckZ, k)

        // Pivot-centered roll compensation so flopping sideways stays DEAD CENTER on the shadow & flush on the floor!
        let rollPivotH: Float = 0.38
        let rollOffsetX: Float = rollPivotH * sin(currentBodyRoll)
        let rollOffsetY: Float = 0.34 * (1.0 - cos(currentBodyRoll))

        rig.bodyPivot.position = SCNVector3(CGFloat(rollOffsetX), CGFloat(heightY + rollOffsetY), 0)
        rig.bodyPivot.scale = SCNVector3(CGFloat(currentScaleX), CGFloat(currentScaleY), CGFloat(currentScaleZ))
        rig.bodyPivot.eulerAngles = SCNVector3(CGFloat(currentBodyPitch), CGFloat(bodySpinY), CGFloat(currentBodyRoll))

        let shadowFactor = max(0.42, 1.0 - heightY * 0.22)
        let flopStretchX: Float = 1.0 + abs(sin(currentBodyRoll)) * 0.22
        rig.shadowNode.scale = SCNVector3(CGFloat(shadowFactor * flopStretchX), CGFloat(shadowFactor), 1.0)
        rig.shadowNode.opacity = CGFloat(max(0.24, 1.0 - heightY * 0.28))

        guard !rig.isGenericCustomUSDZ else { return }

        // Continuous cute bunny nose twitch (faster during sneeze wind-up & nose-boop!)
        let noseSpeed: Float = (state == .sneeze || state == .noseBoop) ? 28.0 : 17.0
        let twitch = sin(t * noseSpeed) * 0.007 + sin(t * 7.1) * 0.003
        rig.noseNode.position = SCNVector3(
            rig.noseRestPos.x,
            rig.noseRestPos.y,
            rig.noseRestPos.z + CGFloat(twitch)
        )

        // Tail lift during poop/pee + excited wag during circling/mounting!
        let tailSpeed: Float = (state == .circlePartner || state == .mountPlay) ? 16.0 : 6.5
        let tailLift: Float = (state == .poop || state == .pee) ? 0.42 : 0.0
        rig.tailPivot.eulerAngles = SCNVector3(CGFloat(tailLift), 0, CGFloat(sin(t * tailSpeed) * 0.18))

        // Head pose in Blender local space (X=pitch, Y=roll, Z=yaw)
        rig.headPivot.eulerAngles = SCNVector3(CGFloat(currentHeadPitch), CGFloat(currentHeadRoll), CGFloat(currentHeadYaw))

        // Ears: quaternion delta with safe natural clamp
        let clampedEarZ = max(-0.30, min(0.62, earBounceZ))
        let clampedEarX = max(-0.25, min(0.40, earBounceX))
        let leftTwitch = sin(t * 3.1 + 0.4) * 0.04
        let rightTwitch = sin(t * 3.7 + 1.2) * 0.05

        if kind == .fondue {
            let flapL = simd_quatf(angle: -(clampedEarZ + leftTwitch), axis: SIMD3<Float>(0, 1, 0))
            let swingL = simd_quatf(angle: clampedEarX, axis: SIMD3<Float>(1, 0, 0))
            rig.leftEarPivot.simdOrientation = swingL * flapL * rig.leftEarRestQuat

            let flapR = simd_quatf(angle: (clampedEarZ + rightTwitch), axis: SIMD3<Float>(0, 1, 0))
            let swingR = simd_quatf(angle: clampedEarX, axis: SIMD3<Float>(1, 0, 0))
            rig.rightEarPivot.simdOrientation = swingR * flapR * rig.rightEarRestQuat
        } else {
            let flapL = simd_quatf(angle: -(clampedEarZ * 1.05 + leftTwitch), axis: SIMD3<Float>(0, 1, 0))
            let swingL = simd_quatf(angle: clampedEarX, axis: SIMD3<Float>(1, 0, 0))
            rig.leftEarPivot.simdOrientation = swingL * flapL * rig.leftEarRestQuat

            let twitchR = simd_quatf(angle: rightTwitch * 1.6, axis: SIMD3<Float>(0, 0, 1))
            let tiltR = simd_quatf(angle: -clampedEarZ * 0.22 + clampedEarX * 0.55 + rightTwitch, axis: SIMD3<Float>(1, 0, 0))
            rig.rightEarPivot.simdOrientation = twitchR * tiltR * rig.rightEarRestQuat
        }

        // Articulated limbs (smoothly interpolated, zero popping!)
        rig.frontLeftLegPivot.eulerAngles.x = CGFloat(currentFrontLegL)
        rig.frontRightLegPivot.eulerAngles.x = CGFloat(currentFrontLegR)
        rig.backLeftLegPivot.eulerAngles.x = CGFloat(currentBackLegL)
        rig.backRightLegPivot.eulerAngles.x = CGFloat(currentBackLegR)

        rig.frontLeftLegPivot.position.z = rig.frontLegRestZ + CGFloat(currentLegTuckZ)
        rig.frontRightLegPivot.position.z = rig.frontLegRestZ + CGFloat(currentLegTuckZ)
        rig.backLeftLegPivot.position.z = rig.backLegRestZ + CGFloat(currentLegTuckZ * 0.65)
        rig.backRightLegPivot.position.z = rig.backLegRestZ + CGFloat(currentLegTuckZ * 0.65)

        // Eyes
        rig.leftEyeOpen.isHidden = eyesClosed
        rig.rightEyeOpen.isHidden = eyesClosed
        rig.leftEyeHappy.isHidden = !eyesClosed
        rig.rightEyeHappy.isHidden = !eyesClosed

        // Yawn open-mouth animation
        let showYawn = yawnOpenAmount > 0.08
        rig.mouthNormal.isHidden = showYawn
        rig.mouthYawn.isHidden = !showYawn
        if showYawn {
            let s = CGFloat(0.35 + yawnOpenAmount * 0.85)
            rig.mouthYawn.scale = SCNVector3(s * 0.85, 1.0, s * 1.15)
        }
    }

    func syncRootTransform() {
        rig.rootNode.position = SCNVector3(CGFloat(position.x), 0, CGFloat(position.y))
        rig.rootNode.eulerAngles = SCNVector3(0, CGFloat(yaw), 0)
        rig.rootNode.scale = SCNVector3(CGFloat(baseScale), CGFloat(baseScale), CGFloat(baseScale))
    }

    // MARK: - Math Helpers

    func clampPositionToBounds(_ bounds: (minX: Float, maxX: Float, minZ: Float, maxZ: Float)) {
        position = clampToBounds(position, bounds: bounds)
    }

    private func clampToBounds(
        _ p: SIMD2<Float>,
        bounds: (minX: Float, maxX: Float, minZ: Float, maxZ: Float)
    ) -> SIMD2<Float> {
        SIMD2<Float>(
            max(bounds.minX, min(bounds.maxX, p.x)),
            max(bounds.minZ, min(bounds.maxZ, p.y))
        )
    }

    private func lerp(_ a: Float, _ b: Float, _ t: Float) -> Float {
        a + (b - a) * min(1, max(0, t))
    }

    private func lerpAngle(_ a: Float, _ b: Float, _ t: Float) -> Float {
        var diff = (b - a).truncatingRemainder(dividingBy: .pi * 2)
        if diff > .pi { diff -= .pi * 2 }
        if diff < -.pi { diff += .pi * 2 }
        return a + diff * t
    }
}
