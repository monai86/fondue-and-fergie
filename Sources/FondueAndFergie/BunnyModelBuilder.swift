import AppKit
import SceneKit

enum BunnyKind: String, CaseIterable {
    case fondue // ฟองดู — สีเทา หูตกทั้ง 2 ข้าง (Holland Lop)
    case fergie // เฟอกี้ — สีขาวขนฟู หูตกข้างซ้าย (Helicopter ear)

    var thaiName: String {
        switch self {
        case .fondue: return "ฟองดู"
        case .fergie: return "เฟอกี้"
        }
    }

    var customModelFilename: String {
        "\(rawValue).usdz"
    }
}

enum BunnyAccessory: String, CaseIterable {
    case none
    case crown
    case bow
    case flower
    case sunglasses

    var thaiTitle: String {
        switch self {
        case .none: return "ไม่ใส่พร็อพ"
        case .crown: return "👑 มงกุฎจิ๋ว"
        case .bow: return "🎀 โบว์ชมพู"
        case .flower: return "🌸 ดอกไม้ทัดหัว"
        case .sunglasses: return "🕶️ แว่นกันแดดเท่ๆ"
        }
    }
}

enum TreatKind: String {
    case carrot
    case strawberry
    case hay

    var eatDuration: Float {
        switch self {
        case .carrot: return 4.2
        case .strawberry: return 3.4
        case .hay: return 6.5
        }
    }
}

struct BunnyRig {
    let kind: BunnyKind
    let rootNode: SCNNode
    let shadowNode: SCNNode
    let bodyPivot: SCNNode
    let torsoNode: SCNNode
    let headPivot: SCNNode
    let accessoryHolder: SCNNode
    let noseNode: SCNNode
    let leftEarPivot: SCNNode
    let rightEarPivot: SCNNode
    let frontLeftLegPivot: SCNNode
    let frontRightLegPivot: SCNNode
    let backLeftLegPivot: SCNNode
    let backRightLegPivot: SCNNode
    let tailPivot: SCNNode
    let leftEyeOpen: SCNNode
    let rightEyeOpen: SCNNode
    let leftEyeHappy: SCNNode
    let rightEyeHappy: SCNNode
    let mouthNormal: SCNNode
    let mouthYawn: SCNNode
    let outlineNodes: [SCNNode]
    let isGenericCustomUSDZ: Bool

    // Rest local transforms (in Blender Z-up local space inside axisFixContainer)
    let leftEarRestQuat: simd_quatf
    let rightEarRestQuat: simd_quatf
    let noseRestPos: SCNVector3
    let frontLegRestZ: CGFloat
    let backLegRestZ: CGFloat
}

enum BunnyModelBuilder {
    static var customModelsDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("FondueAndFergie/Models", isDirectory: true)
    }

    static func ensureCustomModelsDirectory() {
        try? FileManager.default.createDirectory(at: customModelsDirectory, withIntermediateDirectories: true)
    }

    static func buildBunny(kind: BunnyKind) -> BunnyRig {
        // 1. Check user custom override .usdz first
        let customURL = customModelsDirectory.appendingPathComponent(kind.customModelFilename)
        if FileManager.default.fileExists(atPath: customURL.path),
           let rig = loadUSDZRig(kind: kind, url: customURL) {
            return rig
        }

        // 2. Load bundled Blender-sculpted .usdz model
        if let bundledURL = Bundle.main.url(forResource: kind.rawValue, withExtension: "usdz", subdirectory: "Models"),
           let rig = loadUSDZRig(kind: kind, url: bundledURL) {
            return rig
        }

        // 3. Fallback path for `swift run` during local dev
        let devURL = URL(fileURLWithPath: "/Users/porschecaa/.gemini/antigravity/scratch/FondueAndFergie/Resources/Models/\(kind.rawValue).usdz")
        if FileManager.default.fileExists(atPath: devURL.path),
           let rig = loadUSDZRig(kind: kind, url: devURL) {
            return rig
        }

        return makeEmptyFallbackRig(kind: kind)
    }

    private static var cachedShadowTexture: NSImage?

    static func prewarmTextures() {
        cachedShadowTexture = FurTextureGenerator.makeSoftShadowTexture()
        FurTextureGenerator.prewarmBadgeTextures()
    }

    private static func makeShadowNode() -> SCNNode {
        let shadowPlane = SCNPlane(width: 1.65, height: 1.85)
        let shadowMat = SCNMaterial()
        shadowMat.diffuse.contents = cachedShadowTexture ?? FurTextureGenerator.makeSoftShadowTexture()
        shadowMat.lightingModel = .constant
        shadowMat.writesToDepthBuffer = false
        shadowMat.isDoubleSided = true
        shadowPlane.materials = [shadowMat]

        let shadowNode = SCNNode(geometry: shadowPlane)
        shadowNode.eulerAngles.x = -.pi / 2
        shadowNode.position = SCNVector3(0, 0.01, -0.04)
        shadowNode.renderingOrder = -1
        return shadowNode
    }

    private static func loadUSDZRig(kind: BunnyKind, url: URL) -> BunnyRig? {
        guard let loadedScene = try? SCNScene(url: url, options: nil) else { return nil }

        let root = SCNNode()
        root.name = "bunny_\(kind.rawValue)"

        let shadow = makeShadowNode()
        root.addChildNode(shadow)

        let bodyPivot = SCNNode()
        root.addChildNode(bodyPivot)

        // Clone the USDZ hierarchy into an axis-fix container
        let modelContainer = SCNNode()
        for child in loadedScene.rootNode.childNodes {
            modelContainer.addChildNode(child.clone())
        }

        // Check if this is our rigged Blender bunny (has `head_pivot`, `ear_left_pivot`, etc.)
        if let headPivot = modelContainer.childNode(withName: "head_pivot", recursively: true),
           let earL = modelContainer.childNode(withName: "ear_left_pivot", recursively: true),
           let earR = modelContainer.childNode(withName: "ear_right_pivot", recursively: true),
           let nose = modelContainer.childNode(withName: "nose_pivot", recursively: true),
           let flLeg = modelContainer.childNode(withName: "front_left_leg_pivot", recursively: true),
           let frLeg = modelContainer.childNode(withName: "front_right_leg_pivot", recursively: true),
           let blLeg = modelContainer.childNode(withName: "back_left_leg_pivot", recursively: true),
           let brLeg = modelContainer.childNode(withName: "back_right_leg_pivot", recursively: true),
           let tail = modelContainer.childNode(withName: "tail_pivot", recursively: true),
           let eyeOpenL = modelContainer.childNode(withName: "eye_open_left", recursively: true),
           let eyeOpenR = modelContainer.childNode(withName: "eye_open_right", recursively: true),
           let eyeHappyL = modelContainer.childNode(withName: "eye_happy_left", recursively: true),
           let eyeHappyR = modelContainer.childNode(withName: "eye_happy_right", recursively: true) {

            // Convert Blender Z-up / -Y forward -> SceneKit Y-up / +Z forward!
            modelContainer.eulerAngles.x = -.pi / 2
            // Slightly plump scale for charming desktop presence
            modelContainer.scale = SCNVector3(1.12, 1.12, 1.12)
            bodyPivot.addChildNode(modelContainer)

            // Ensure soft matte plush lighting + add crisp 3D Inverted-Hull Toon Outline!
            let outlineColor = (kind == .fondue)
                ? NSColor(calibratedRed: 0.20, green: 0.19, blue: 0.23, alpha: 1.0) // Soft charcoal ink for Fondue
                : NSColor(calibratedRed: 0.34, green: 0.26, blue: 0.22, alpha: 1.0) // Warm cocoa-brown ink for Fergie (like Cursor Buddy!)

            var createdOutlines: [SCNNode] = []
            var meshNodesToOutline: [(SCNNode, Float)] = []

            modelContainer.enumerateChildNodes { node, _ in
                if let mats = node.geometry?.materials {
                    let n = (node.name ?? "").lowercased()
                    for m in mats {
                        if n.contains("catch") {
                            m.emission.contents = NSColor.white
                            m.lightingModel = .constant
                        } else if n.contains("eyeball") {
                            // Fast glossy eye highlight
                            m.lightingModel = .blinn
                            m.specular.contents = NSColor(calibratedWhite: 0.7, alpha: 1.0)
                            m.shininess = 0.85
                        } else {
                            // Ultra-fast soft matte plush shading (5x lighter GPU shader than full IBL PBR!)
                            m.lightingModel = .lambert
                        }
                    }
                }
                if node.geometry != nil {
                    let n = (node.name ?? "").lowercased()
                    // Outline main silhouette parts only (head, torso, ears, paws, tail)
                    let skip = n.contains("eye") || n.contains("catch") || n.contains("happy") ||
                               n.contains("mouth") || n.contains("nose") || n.contains("inner") ||
                               n.contains("whisker") || n.contains("yawn") || n.contains("neck") ||
                               n.contains("thigh")
                    if !skip {
                        let thickness: Float = n.contains("ear") ? 0.017 : (n.contains("paw") || n.contains("foot") ? 0.016 : 0.024)
                        meshNodesToOutline.append((node, thickness))
                    }
                }
            }

            for (meshNode, thickness) in meshNodesToOutline {
                if let outline = makeOutlineChild(for: meshNode, color: outlineColor, thickness: thickness) {
                    meshNode.addChildNode(outline)
                    createdOutlines.append(outline)
                }
            }

            eyeHappyL.isHidden = true
            eyeHappyR.isHidden = true

            let mouthNormal = modelContainer.childNode(withName: "mouth_w", recursively: true) ?? SCNNode()
            let mouthYawn = modelContainer.childNode(withName: "mouth_yawn", recursively: true) ?? SCNNode()
            mouthYawn.isHidden = true

            let torso = modelContainer.childNode(withName: "torso", recursively: true) ?? modelContainer

            // Mount accessory holder right on top of the bunny's head (Blender local Z-up / -Y forward space)
            let accessoryHolder = SCNNode()
            accessoryHolder.name = "accessory_holder"
            headPivot.addChildNode(accessoryHolder)

            return BunnyRig(
                kind: kind,
                rootNode: root,
                shadowNode: shadow,
                bodyPivot: bodyPivot,
                torsoNode: torso,
                headPivot: headPivot,
                accessoryHolder: accessoryHolder,
                noseNode: nose,
                leftEarPivot: earL,
                rightEarPivot: earR,
                frontLeftLegPivot: flLeg,
                frontRightLegPivot: frLeg,
                backLeftLegPivot: blLeg,
                backRightLegPivot: brLeg,
                tailPivot: tail,
                leftEyeOpen: eyeOpenL,
                rightEyeOpen: eyeOpenR,
                leftEyeHappy: eyeHappyL,
                rightEyeHappy: eyeHappyR,
                mouthNormal: mouthNormal,
                mouthYawn: mouthYawn,
                outlineNodes: createdOutlines,
                isGenericCustomUSDZ: false,
                leftEarRestQuat: earL.simdOrientation,
                rightEarRestQuat: earR.simdOrientation,
                noseRestPos: nose.position,
                frontLegRestZ: flLeg.position.z,
                backLegRestZ: blLeg.position.z
            )
        }

        // Generic user-supplied .usdz (e.g. from Tripo3D / Meshy / Sketchfab)
        let (minV, maxV) = modelContainer.boundingBox
        let sizeX = max(0.001, maxV.x - minV.x)
        let sizeY = max(0.001, maxV.y - minV.y)
        let sizeZ = max(0.001, maxV.z - minV.z)
        let maxDim = max(sizeX, max(sizeY, sizeZ))
        let targetScale: CGFloat = 1.45 / CGFloat(maxDim)
        modelContainer.scale = SCNVector3(targetScale, targetScale, targetScale)
        modelContainer.position = SCNVector3(
            -((minV.x + maxV.x) * 0.5) * targetScale,
            -minV.y * targetScale,
            -((minV.z + maxV.z) * 0.5) * targetScale
        )
        bodyPivot.addChildNode(modelContainer)

        let dummy = SCNNode()
        return BunnyRig(
            kind: kind,
            rootNode: root,
            shadowNode: shadow,
            bodyPivot: bodyPivot,
            torsoNode: modelContainer,
            headPivot: dummy,
            accessoryHolder: dummy,
            noseNode: dummy,
            leftEarPivot: dummy,
            rightEarPivot: dummy,
            frontLeftLegPivot: dummy,
            frontRightLegPivot: dummy,
            backLeftLegPivot: dummy,
            backRightLegPivot: dummy,
            tailPivot: dummy,
            leftEyeOpen: dummy,
            rightEyeOpen: dummy,
            leftEyeHappy: dummy,
            rightEyeHappy: dummy,
            mouthNormal: dummy,
            mouthYawn: dummy,
            outlineNodes: [],
            isGenericCustomUSDZ: true,
            leftEarRestQuat: simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0)),
            rightEarRestQuat: simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0)),
            noseRestPos: SCNVector3Zero,
            frontLegRestZ: 0,
            backLegRestZ: 0
        )
    }

    /// Inverted-Hull 3D Toon Ink Outline (renders crisp back-face shell pushed along smooth normals!)
    private static func makeOutlineChild(for node: SCNNode, color: NSColor, thickness: Float) -> SCNNode? {
        guard let sourceGeo = node.geometry?.copy() as? SCNGeometry else { return nil }
        let mat = SCNMaterial()
        mat.lightingModel = .constant
        mat.diffuse.contents = color
        mat.cullMode = .front
        mat.writesToDepthBuffer = true
        mat.shaderModifiers = [
            .geometry: """
            #pragma body
            _geometry.position.xyz += normalize(_geometry.normal) * \(thickness);
            """
        ]
        sourceGeo.materials = [mat]
        let outlineNode = SCNNode(geometry: sourceGeo)
        outlineNode.name = "toon_outline"
        return outlineNode
    }

    private static func makeEmptyFallbackRig(kind: BunnyKind) -> BunnyRig {
        let root = SCNNode()
        let shadow = makeShadowNode()
        let bodyPivot = SCNNode()
        root.addChildNode(shadow)
        root.addChildNode(bodyPivot)
        let dummy = SCNNode()
        return BunnyRig(
            kind: kind,
            rootNode: root,
            shadowNode: shadow,
            bodyPivot: bodyPivot,
            torsoNode: dummy,
            headPivot: dummy,
            accessoryHolder: dummy,
            noseNode: dummy,
            leftEarPivot: dummy,
            rightEarPivot: dummy,
            frontLeftLegPivot: dummy,
            frontRightLegPivot: dummy,
            backLeftLegPivot: dummy,
            backRightLegPivot: dummy,
            tailPivot: dummy,
            leftEyeOpen: dummy,
            rightEyeOpen: dummy,
            leftEyeHappy: dummy,
            rightEyeHappy: dummy,
            mouthNormal: dummy,
            mouthYawn: dummy,
            outlineNodes: [],
            isGenericCustomUSDZ: true,
            leftEarRestQuat: simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0)),
            rightEarRestQuat: simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0)),
            noseRestPos: SCNVector3Zero,
            frontLegRestZ: 0,
            backLegRestZ: 0
        )
    }

    /// Cute plump 3D carrot treat!
    static func makeCarrotNode() -> SCNNode {
        let root = SCNNode()
        root.name = "carrot_treat"

        let shadow = makeShadowNode()
        shadow.scale = SCNVector3(0.42, 0.42, 0.42)
        root.addChildNode(shadow)

        let bodyHolder = SCNNode()
        bodyHolder.position = SCNVector3(0, 0.16, 0)
        bodyHolder.eulerAngles = SCNVector3(0.15, 0.4, .pi / 2.2)
        root.addChildNode(bodyHolder)

        let orangeMat = SCNMaterial()
        orangeMat.lightingModel = .physicallyBased
        orangeMat.diffuse.contents = NSColor(calibratedRed: 0.99, green: 0.50, blue: 0.16, alpha: 1.0)
        orangeMat.roughness.contents = 0.65

        let carrotGeo = SCNCone(topRadius: 0.03, bottomRadius: 0.15, height: 0.62)
        carrotGeo.materials = [orangeMat]
        let carrotMesh = SCNNode(geometry: carrotGeo)
        if let outline = makeOutlineChild(for: carrotMesh, color: NSColor(calibratedRed: 0.36, green: 0.22, blue: 0.14, alpha: 1.0), thickness: 0.015) {
            carrotMesh.addChildNode(outline)
        }
        bodyHolder.addChildNode(carrotMesh)

        let leafMat = SCNMaterial()
        leafMat.lightingModel = .physicallyBased
        leafMat.diffuse.contents = NSColor(calibratedRed: 0.28, green: 0.74, blue: 0.30, alpha: 1.0)
        leafMat.roughness.contents = 0.72

        for i in 0..<4 {
            let leafGeo = SCNCapsule(capRadius: 0.036, height: 0.26)
            leafGeo.materials = [leafMat]
            let leaf = SCNNode(geometry: leafGeo)
            let angle = CGFloat(i) * (.pi / 2) + 0.3
            leaf.position = SCNVector3(cos(angle) * 0.05, -0.38, sin(angle) * 0.05)
            leaf.eulerAngles = SCNVector3(sin(angle) * 0.45, 0, -cos(angle) * 0.45)
            bodyHolder.addChildNode(leaf)
        }

        return root
    }

    static func makeTreatNode(kind: TreatKind) -> SCNNode {
        switch kind {
        case .carrot:
            return makeCarrotNode()
        case .strawberry:
            return makeStrawberryNode()
        case .hay:
            return makeHayPileNode()
        }
    }

    /// Sweet 3D Strawberry treat 🍓
    static func makeStrawberryNode() -> SCNNode {
        let root = SCNNode()
        root.name = "strawberry_treat"

        let shadow = makeShadowNode()
        shadow.scale = SCNVector3(0.36, 0.36, 0.36)
        root.addChildNode(shadow)

        let holder = SCNNode()
        holder.position = SCNVector3(0, 0.20, 0)
        holder.eulerAngles.z = 0.22
        root.addChildNode(holder)

        let berryMat = SCNMaterial()
        berryMat.lightingModel = .physicallyBased
        berryMat.diffuse.contents = NSColor(calibratedRed: 0.94, green: 0.22, blue: 0.30, alpha: 1.0)
        berryMat.roughness.contents = 0.48

        let berryGeo = SCNSphere(radius: 0.20)
        berryGeo.materials = [berryMat]
        let berry = SCNNode(geometry: berryGeo)
        berry.scale = SCNVector3(0.95, 1.15, 0.95)
        if let outline = makeOutlineChild(for: berry, color: NSColor(calibratedRed: 0.42, green: 0.10, blue: 0.14, alpha: 1.0), thickness: 0.014) {
            berry.addChildNode(outline)
        }
        holder.addChildNode(berry)

        // Tiny yellow seeds
        let seedMat = SCNMaterial()
        seedMat.lightingModel = .constant
        seedMat.diffuse.contents = NSColor(calibratedRed: 1.0, green: 0.90, blue: 0.45, alpha: 1.0)
        for i in 0..<8 {
            let a = CGFloat(i) * (.pi / 4.0)
            let y: CGFloat = (i % 2 == 0) ? 0.04 : -0.05
            let seed = SCNNode(geometry: SCNSphere(radius: 0.018))
            seed.geometry?.materials = [seedMat]
            seed.position = SCNVector3(cos(a) * 0.185, y, sin(a) * 0.185)
            holder.addChildNode(seed)
        }

        // Cute green leaf cap
        let leafMat = SCNMaterial()
        leafMat.lightingModel = .physicallyBased
        leafMat.diffuse.contents = NSColor(calibratedRed: 0.26, green: 0.72, blue: 0.28, alpha: 1.0)
        for i in 0..<5 {
            let a = CGFloat(i) * (2 * .pi / 5)
            let leaf = SCNNode(geometry: SCNCapsule(capRadius: 0.032, height: 0.18))
            leaf.geometry?.materials = [leafMat]
            leaf.position = SCNVector3(cos(a) * 0.07, 0.21, sin(a) * 0.07)
            leaf.eulerAngles = SCNVector3(sin(a) * 1.1, 0, -cos(a) * 1.1)
            holder.addChildNode(leaf)
        }
        return root
    }

    /// Cozy bundle of Timothy Hay 🌿
    static func makeHayPileNode() -> SCNNode {
        let root = SCNNode()
        root.name = "hay_treat"

        let shadow = makeShadowNode()
        shadow.scale = SCNVector3(0.58, 0.58, 0.58)
        root.addChildNode(shadow)

        let colors = [
            NSColor(calibratedRed: 0.58, green: 0.68, blue: 0.30, alpha: 1.0),
            NSColor(calibratedRed: 0.72, green: 0.75, blue: 0.36, alpha: 1.0),
            NSColor(calibratedRed: 0.48, green: 0.60, blue: 0.26, alpha: 1.0)
        ]
        for i in 0..<14 {
            let mat = SCNMaterial()
            mat.lightingModel = .physicallyBased
            mat.diffuse.contents = colors[i % colors.count]
            mat.roughness.contents = 0.88
            let stalk = SCNNode(geometry: SCNCapsule(capRadius: 0.028, height: 0.68))
            stalk.geometry?.materials = [mat]
            let angle = CGFloat(i) * 0.48
            stalk.position = SCNVector3(
                cos(angle) * 0.12,
                0.08 + CGFloat(i % 3) * 0.045,
                sin(angle) * 0.12
            )
            stalk.eulerAngles = SCNVector3(
                .pi / 2 + CGFloat((i % 5) - 2) * 0.08,
                angle,
                CGFloat((i % 3) - 1) * 0.15
            )
            if let outline = makeOutlineChild(for: stalk, color: NSColor(calibratedRed: 0.25, green: 0.30, blue: 0.14, alpha: 1.0), thickness: 0.008) {
                stalk.addChildNode(outline)
            }
            root.addChildNode(stalk)
        }
        return root
    }

    /// Bouncy pastel 3D play ball 🧶
    static func makePlayBallNode() -> SCNNode {
        let root = SCNNode()
        root.name = "play_ball"

        let shadow = makeShadowNode()
        shadow.scale = SCNVector3(0.45, 0.45, 0.45)
        root.addChildNode(shadow)

        let ballHolder = SCNNode()
        ballHolder.name = "ball_mesh_holder"
        ballHolder.position = SCNVector3(0, 0.26, 0)
        root.addChildNode(ballHolder)

        let ballMat = SCNMaterial()
        ballMat.lightingModel = .physicallyBased
        ballMat.diffuse.contents = NSColor(calibratedRed: 1.0, green: 0.62, blue: 0.72, alpha: 1.0)
        ballMat.roughness.contents = 0.42

        let sphere = SCNSphere(radius: 0.26)
        sphere.materials = [ballMat]
        let mesh = SCNNode(geometry: sphere)
        if let outline = makeOutlineChild(for: mesh, color: NSColor(calibratedRed: 0.45, green: 0.22, blue: 0.28, alpha: 1.0), thickness: 0.016) {
            mesh.addChildNode(outline)
        }
        ballHolder.addChildNode(mesh)

        // Cute white stripe band around ball so rolling rotation is clearly visible!
        let bandMat = SCNMaterial()
        bandMat.lightingModel = .physicallyBased
        bandMat.diffuse.contents = NSColor(calibratedRed: 1.0, green: 0.96, blue: 0.76, alpha: 1.0)
        let band = SCNNode(geometry: SCNTorus(ringRadius: 0.255, pipeRadius: 0.032))
        band.geometry?.materials = [bandMat]
        ballHolder.addChildNode(band)

        let band2 = SCNNode(geometry: SCNTorus(ringRadius: 0.255, pipeRadius: 0.032))
        band2.geometry?.materials = [bandMat]
        band2.eulerAngles.x = .pi / 2
        ballHolder.addChildNode(band2)

        return root
    }

    /// Iridescent floating soap bubble 🫧
    static func makeBubbleNode(radius: CGFloat = 0.22) -> SCNNode {
        let sphere = SCNSphere(radius: radius)
        let mat = SCNMaterial()
        mat.lightingModel = .physicallyBased
        mat.diffuse.contents = NSColor(calibratedRed: 0.74, green: 0.91, blue: 1.0, alpha: 0.34)
        mat.emission.contents = NSColor(calibratedRed: 0.85, green: 0.78, blue: 1.0, alpha: 0.28)
        mat.roughness.contents = 0.06
        mat.metalness.contents = 0.1
        mat.isDoubleSided = true
        sphere.materials = [mat]

        let node = SCNNode(geometry: sphere)
        // Tiny shiny bubble highlight
        let shineMat = SCNMaterial()
        shineMat.lightingModel = .constant
        shineMat.diffuse.contents = NSColor.white.withAlphaComponent(0.92)
        let shine = SCNNode(geometry: SCNSphere(radius: radius * 0.22))
        shine.geometry?.materials = [shineMat]
        shine.position = SCNVector3(-radius * 0.36, radius * 0.40, radius * 0.52)
        node.addChildNode(shine)

        return node
    }

    /// Glowing pink-red laser pointer dot on the desktop!
    static func makeLaserDotNode() -> SCNNode {
        let root = SCNNode()
        let glowPlane = SCNPlane(width: 0.52, height: 0.52)
        let glowMat = SCNMaterial()
        glowMat.lightingModel = .constant
        glowMat.diffuse.contents = NSColor(calibratedRed: 1.0, green: 0.22, blue: 0.42, alpha: 0.35)
        glowMat.writesToDepthBuffer = false
        glowPlane.materials = [glowMat]
        glowPlane.cornerRadius = 0.26
        let glow = SCNNode(geometry: glowPlane)
        glow.eulerAngles.x = -.pi / 2
        glow.position.y = 0.02
        root.addChildNode(glow)

        let corePlane = SCNPlane(width: 0.20, height: 0.20)
        let coreMat = SCNMaterial()
        coreMat.lightingModel = .constant
        coreMat.diffuse.contents = NSColor(calibratedRed: 1.0, green: 0.14, blue: 0.32, alpha: 0.95)
        coreMat.writesToDepthBuffer = false
        corePlane.materials = [coreMat]
        corePlane.cornerRadius = 0.10
        let core = SCNNode(geometry: corePlane)
        core.eulerAngles.x = -.pi / 2
        core.position.y = 0.03
        root.addChildNode(core)

        return root
    }

    /// Build cute 3D head accessory mounted in Blender local Z-up / -Y forward space inside `head_pivot`!
    static func makeAccessoryNode(_ accessory: BunnyAccessory) -> SCNNode? {
        switch accessory {
        case .none:
            return nil

        case .crown:
            let root = SCNNode()
            root.position = SCNVector3(0, -0.04, 0.365) // Right on top of bunny's head (+Z is up!)
            let goldMat = SCNMaterial()
            goldMat.lightingModel = .physicallyBased
            goldMat.diffuse.contents = NSColor(calibratedRed: 1.0, green: 0.82, blue: 0.24, alpha: 1.0)
            goldMat.metalness.contents = 0.45
            goldMat.roughness.contents = 0.28

            let baseGeo = SCNCylinder(radius: 0.125, height: 0.07)
            baseGeo.materials = [goldMat]
            let base = SCNNode(geometry: baseGeo)
            base.eulerAngles.x = .pi / 2 // Cylinder Y -> Z up
            if let outline = makeOutlineChild(for: base, color: NSColor(calibratedRed: 0.45, green: 0.30, blue: 0.08, alpha: 1.0), thickness: 0.010) {
                base.addChildNode(outline)
            }
            root.addChildNode(base)

            for i in 0..<5 {
                let a = CGFloat(i) * (2 * .pi / 5)
                let spike = SCNNode(geometry: SCNCone(topRadius: 0.01, bottomRadius: 0.042, height: 0.11))
                spike.geometry?.materials = [goldMat]
                spike.eulerAngles.x = .pi / 2
                spike.position = SCNVector3(cos(a) * 0.095, sin(a) * 0.095, 0.07)
                root.addChildNode(spike)

                let gem = SCNNode(geometry: SCNSphere(radius: 0.022))
                let gemMat = SCNMaterial()
                gemMat.lightingModel = .constant
                gemMat.diffuse.contents = (i % 2 == 0)
                    ? NSColor(calibratedRed: 1.0, green: 0.36, blue: 0.56, alpha: 1.0)
                    : NSColor(calibratedRed: 0.42, green: 0.82, blue: 1.0, alpha: 1.0)
                gem.geometry?.materials = [gemMat]
                gem.position = SCNVector3(cos(a) * 0.095, sin(a) * 0.095, 0.125)
                root.addChildNode(gem)
            }
            return root

        case .bow:
            let root = SCNNode()
            root.position = SCNVector3(0.11, -0.14, 0.345) // Cute side-top pastel bow!
            root.eulerAngles = SCNVector3(0.22, 0.25, -0.20)
            let pinkMat = SCNMaterial()
            pinkMat.lightingModel = .physicallyBased
            pinkMat.diffuse.contents = NSColor(calibratedRed: 1.0, green: 0.56, blue: 0.72, alpha: 1.0)
            pinkMat.roughness.contents = 0.65

            let knot = SCNNode(geometry: SCNSphere(radius: 0.052))
            knot.geometry?.materials = [pinkMat]
            root.addChildNode(knot)

            for side: CGFloat in [-1, 1] {
                let loop = SCNNode(geometry: SCNSphere(radius: 0.088))
                loop.geometry?.materials = [pinkMat]
                loop.scale = SCNVector3(1.25, 0.58, 0.92)
                loop.position = SCNVector3(side * 0.095, 0, 0.01)
                loop.eulerAngles.y = side * -0.18
                if let outline = makeOutlineChild(for: loop, color: NSColor(calibratedRed: 0.48, green: 0.20, blue: 0.30, alpha: 1.0), thickness: 0.011) {
                    loop.addChildNode(outline)
                }
                root.addChildNode(loop)
            }
            return root

        case .flower:
            let root = SCNNode()
            root.position = SCNVector3(0.13, -0.13, 0.34)
            root.eulerAngles = SCNVector3(0.32, 0.28, 0)
            let centerMat = SCNMaterial()
            centerMat.lightingModel = .physicallyBased
            centerMat.diffuse.contents = NSColor(calibratedRed: 1.0, green: 0.80, blue: 0.22, alpha: 1.0)
            let center = SCNNode(geometry: SCNSphere(radius: 0.055))
            center.geometry?.materials = [centerMat]
            root.addChildNode(center)

            let petalMat = SCNMaterial()
            petalMat.lightingModel = .physicallyBased
            petalMat.diffuse.contents = NSColor(calibratedRed: 1.0, green: 0.94, blue: 0.96, alpha: 1.0)
            for i in 0..<6 {
                let a = CGFloat(i) * (2 * .pi / 6)
                let petal = SCNNode(geometry: SCNSphere(radius: 0.052))
                petal.geometry?.materials = [petalMat]
                petal.scale = SCNVector3(1.15, 0.85, 0.55)
                petal.position = SCNVector3(cos(a) * 0.082, sin(a) * 0.082, -0.005)
                if let outline = makeOutlineChild(for: petal, color: NSColor(calibratedRed: 0.46, green: 0.34, blue: 0.38, alpha: 1.0), thickness: 0.009) {
                    petal.addChildNode(outline)
                }
                root.addChildNode(petal)
            }
            return root

        case .sunglasses:
            let root = SCNNode()
            root.position = SCNVector3(0, -0.375, 0.005) // Right over both glossy eyes!
            let frameMat = SCNMaterial()
            frameMat.lightingModel = .physicallyBased
            frameMat.diffuse.contents = NSColor(calibratedRed: 0.14, green: 0.14, blue: 0.18, alpha: 1.0)
            frameMat.roughness.contents = 0.22

            let lensMat = SCNMaterial()
            lensMat.lightingModel = .physicallyBased
            lensMat.diffuse.contents = NSColor(calibratedRed: 0.08, green: 0.10, blue: 0.16, alpha: 0.92)
            lensMat.metalness.contents = 0.55
            lensMat.roughness.contents = 0.08

            for side: CGFloat in [-1, 1] {
                let lens = SCNNode(geometry: SCNCylinder(radius: 0.102, height: 0.025))
                lens.geometry?.materials = [lensMat]
                lens.position = SCNVector3(side * 0.165, 0.035, 0)
                lens.eulerAngles.z = side * 0.32
                root.addChildNode(lens)

                let rim = SCNNode(geometry: SCNTorus(ringRadius: 0.104, pipeRadius: 0.015))
                rim.geometry?.materials = [frameMat]
                rim.position = SCNVector3(side * 0.165, 0.035, 0)
                rim.eulerAngles.z = side * 0.32
                root.addChildNode(rim)
            }
            let bridge = SCNNode(geometry: SCNCapsule(capRadius: 0.014, height: 0.14))
            bridge.geometry?.materials = [frameMat]
            bridge.eulerAngles.z = .pi / 2
            bridge.position = SCNVector3(0, 0.0, 0.025)
            root.addChildNode(bridge)

            return root
        }
    }

    /// Cute round bunny poop pellet ("เม็ดโกโก้ครั้นช์" 💩) — clickable to sweep clean!
    static func makePoopPelletNode() -> SCNNode {
        let root = SCNNode()
        root.name = "bunny_poop"

        let shadow = makeShadowNode()
        shadow.scale = SCNVector3(0.14, 0.14, 0.14)
        root.addChildNode(shadow)

        let mat = SCNMaterial()
        mat.lightingModel = .physicallyBased
        mat.diffuse.contents = NSColor(calibratedRed: 0.27, green: 0.18, blue: 0.12, alpha: 1.0)
        mat.roughness.contents = 0.52

        let sphere = SCNSphere(radius: 0.072)
        sphere.materials = [mat]
        let pellet = SCNNode(geometry: sphere)
        pellet.position = SCNVector3(0, 0.068, 0)
        pellet.scale = SCNVector3(1.05, 0.92, 1.0)
        if let outline = makeOutlineChild(for: pellet, color: NSColor(calibratedRed: 0.14, green: 0.08, blue: 0.05, alpha: 1.0), thickness: 0.009) {
            pellet.addChildNode(outline)
        }
        root.addChildNode(pellet)
        return root
    }

    /// Cute glossy pastel-yellow bunny pee puddle 💧 — clickable to mop up!
    static func makePeePuddleNode() -> SCNNode {
        let root = SCNNode()
        root.name = "bunny_pee"

        let puddleMat = SCNMaterial()
        puddleMat.lightingModel = .constant
        puddleMat.diffuse.contents = NSColor(calibratedRed: 0.99, green: 0.88, blue: 0.44, alpha: 0.78)
        puddleMat.writesToDepthBuffer = false

        let rimMat = SCNMaterial()
        rimMat.lightingModel = .constant
        rimMat.diffuse.contents = NSColor(calibratedRed: 0.76, green: 0.62, blue: 0.20, alpha: 0.55)
        rimMat.writesToDepthBuffer = false

        // Organic 3-lobe puddle shape lying flat on desktop
        let lobes: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (0.0, 0.0, 0.56, 0.44),
            (0.18, 0.10, 0.34, 0.28),
            (-0.18, -0.08, 0.30, 0.26)
        ]
        for (lx, lz, w, h) in lobes {
            let rimPlane = SCNPlane(width: w + 0.04, height: h + 0.04)
            rimPlane.cornerRadius = min(w, h) * 0.5
            rimPlane.materials = [rimMat]
            let rim = SCNNode(geometry: rimPlane)
            rim.eulerAngles.x = -.pi / 2
            rim.position = SCNVector3(lx, 0.012, lz)
            root.addChildNode(rim)

            let plane = SCNPlane(width: w, height: h)
            plane.cornerRadius = min(w, h) * 0.5
            plane.materials = [puddleMat]
            let lobe = SCNNode(geometry: plane)
            lobe.eulerAngles.x = -.pi / 2
            lobe.position = SCNVector3(lx, 0.016, lz)
            root.addChildNode(lobe)
        }

        // Tiny glossy white highlight glint on the puddle
        let glintMat = SCNMaterial()
        glintMat.lightingModel = .constant
        glintMat.diffuse.contents = NSColor.white.withAlphaComponent(0.75)
        glintMat.writesToDepthBuffer = false
        let glintPlane = SCNPlane(width: 0.14, height: 0.06)
        glintPlane.cornerRadius = 0.03
        glintPlane.materials = [glintMat]
        let glint = SCNNode(geometry: glintPlane)
        glint.eulerAngles.x = -.pi / 2
        glint.position = SCNVector3(-0.08, 0.020, -0.05)
        root.addChildNode(glint)

        return root
    }

    /// Expanding shockwave ring on the desktop when a bunny THUMPS its hind foot! 🐾💢
    static func makeThumpRingNode() -> SCNNode {
        let torus = SCNTorus(ringRadius: 0.35, pipeRadius: 0.032)
        let mat = SCNMaterial()
        mat.lightingModel = .constant
        mat.diffuse.contents = NSColor(calibratedRed: 1.0, green: 0.52, blue: 0.42, alpha: 0.85)
        mat.writesToDepthBuffer = false
        torus.materials = [mat]
        let node = SCNNode(geometry: torus)
        node.position = SCNVector3(0, 0.03, 0)
        return node
    }

    /// Floating billboard badge (❤️, Zzz, ✨)
    static func makeFloatingBadge(text: String, color: NSColor, size: CGFloat = 0.55) -> SCNNode {
        let plane = SCNPlane(width: size, height: size)
        let mat = SCNMaterial()
        mat.diffuse.contents = FurTextureGenerator.makeBadgeTexture(text: text, color: color)
        mat.lightingModel = .constant
        mat.writesToDepthBuffer = false
        mat.isDoubleSided = true
        plane.materials = [mat]

        let node = SCNNode(geometry: plane)
        let billboard = SCNBillboardConstraint()
        billboard.freeAxes = .all
        node.constraints = [billboard]
        node.renderingOrder = 10
        return node
    }
}
