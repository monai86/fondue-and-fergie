import AppKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var overlayController: DesktopOverlayController!

    private var followCursorItem: NSMenuItem!
    private var brushModeItem: NSMenuItem!
    private var laserModeItem: NSMenuItem!
    private var playBallItem: NSMenuItem!
    private var outlineItem: NSMenuItem!
    private var batterySaverItem: NSMenuItem!
    private var hideFullscreenItem: NSMenuItem!
    private var launchAtLoginItem: NSMenuItem!
    private var showFondueItem: NSMenuItem!
    private var showFergieItem: NSMenuItem!
    private var pauseHideItem: NSMenuItem!
    private var scaleSmallItem: NSMenuItem!
    private var scaleNormalItem: NSMenuItem!
    private var scaleLargeItem: NSMenuItem!

    private var fondueAccItems: [BunnyAccessory: NSMenuItem] = [:]
    private var fergieAccItems: [BunnyAccessory: NSMenuItem] = [:]

    func applicationDidFinishLaunching(_ notification: Notification) {
        BunnyModelBuilder.ensureCustomModelsDirectory()
        writeCustomModelsReadmeIfNeeded()

        overlayController = DesktopOverlayController()
        setupMenuBar()
        syncMenuStates()
    }

    func applicationWillTerminate(_ notification: Notification) {
        overlayController?.saveState()
    }

    func menuWillOpen(_ menu: NSMenu) {
        syncMenuStates()
    }

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.title = "🐰"
            button.toolTip = "ฟองดู & เฟอกี้ — กระต่าย 3D วิ่งเล่นบน Mac"
        }

        let menu = NSMenu()
        menu.delegate = self

        let titleItem = NSMenuItem(title: "🐰 ฟองดู (เทา) & เฟอกี้ (ขาว)", action: nil, keyEquivalent: "")
        titleItem.isEnabled = false
        menu.addItem(titleItem)

        let hintItem = NSMenuItem(title: "   ลูบหัว / คลิก / ดับเบิลคลิกอ้อน / ลากอุ้ม / คลิกขวา", action: nil, keyEquivalent: "")
        hintItem.isEnabled = false
        menu.addItem(hintItem)

        menu.addItem(.separator())

        // --- ให้อาหาร & ขนม ---
        let treatMenu = NSMenu()
        let carrotItem = NSMenuItem(title: "🥕 แครอทกรอบๆ", action: #selector(dropCarrot), keyEquivalent: "c")
        carrotItem.target = self
        treatMenu.addItem(carrotItem)

        let berryItem = NSMenuItem(title: "🍓 สตรอว์เบอร์รีหวานๆ", action: #selector(dropStrawberry), keyEquivalent: "")
        berryItem.target = self
        treatMenu.addItem(berryItem)

        let hayItem = NSMenuItem(title: "🌿 กองหญ้าทิโมธี", action: #selector(dropHay), keyEquivalent: "")
        hayItem.target = self
        treatMenu.addItem(hayItem)

        let treatRoot = NSMenuItem(title: "🍽️ ให้อาหาร & ขนม", action: nil, keyEquivalent: "")
        treatRoot.submenu = treatMenu
        menu.addItem(treatRoot)

        let cleanAllItem = NSMenuItem(title: "🧹 กวาดอึ & เช็ดฉี่ทั้งหมดบนจอ", action: #selector(cleanAllMesses), keyEquivalent: "k")
        cleanAllItem.target = self
        menu.addItem(cleanAllItem)

        brushModeItem = NSMenuItem(title: "🪥 โหมดแปรงขนน้อง (เอาเมาส์ถูตัวน้อง!)", action: #selector(toggleBrushMode), keyEquivalent: "")
        brushModeItem.target = self
        brushModeItem.state = .off
        menu.addItem(brushModeItem)

        // --- ของเล่น & กิจกรรม ---
        playBallItem = NSMenuItem(title: "🧶 โยนลูกบอลเล่นกับน้อง (ปัดบอลด้วยเมาส์ได้!)", action: #selector(toggleBall), keyEquivalent: "p")
        playBallItem.target = self
        menu.addItem(playBallItem)

        let bubbleItem = NSMenuItem(title: "🫧 เป่าฟองสบู่ให้น้องกระโดดงับ", action: #selector(blowBubbles), keyEquivalent: "")
        bubbleItem.target = self
        menu.addItem(bubbleItem)

        laserModeItem = NSMenuItem(title: "🔴 โหมดไฟเลเซอร์ล่อน้องวิ่งไล่", action: #selector(toggleLaserMode), keyEquivalent: "l")
        laserModeItem.target = self
        laserModeItem.state = .off
        menu.addItem(laserModeItem)

        followCursorItem = NSMenuItem(title: "🐭 โหมดเดินตามเมาส์", action: #selector(toggleFollowCursor), keyEquivalent: "f")
        followCursorItem.target = self
        followCursorItem.state = .off
        menu.addItem(followCursorItem)

        menu.addItem(.separator())

        // --- สั่งท่าทางน่ารักๆ ---
        let trickMenu = NSMenu()
        let binkyItem = NSMenuItem(title: "✨ กระโดดดีใจ (Binky!)", action: #selector(doBinky), keyEquivalent: "b")
        binkyItem.target = self
        trickMenu.addItem(binkyItem)

        let begItem = NSMenuItem(title: "🥺 ยืน 2 ขาอ้อนขอขนม", action: #selector(doBeg), keyEquivalent: "")
        begItem.target = self
        trickMenu.addItem(begItem)

        let cuddleItem = NSMenuItem(title: "🍞 เรียกมานอนหมอบคู่กัน", action: #selector(doCuddle), keyEquivalent: "")
        cuddleItem.target = self
        trickMenu.addItem(cuddleItem)

        let flopItem = NSMenuItem(title: "💤 นอนแผ่ตะแคง / ยืดขา (Flop & Sploot)", action: #selector(doFlop), keyEquivalent: "")
        flopItem.target = self
        trickMenu.addItem(flopItem)

        let stretchItem = NSMenuItem(title: "🧘 บิดขี้เกียจ + หาวกว้างๆ", action: #selector(doStretchYawn), keyEquivalent: "")
        stretchItem.target = self
        trickMenu.addItem(stretchItem)

        let sneezeItem = NSMenuItem(title: "🤧 จาม ฮัดชิ้ว!", action: #selector(doSneeze), keyEquivalent: "")
        sneezeItem.target = self
        trickMenu.addItem(sneezeItem)

        let thumpItem = NSMenuItem(title: "🐾 ทุบเท้า ตึง!! (Thump!)", action: #selector(doThump), keyEquivalent: "")
        thumpItem.target = self
        trickMenu.addItem(thumpItem)

        let poopItem = NSMenuItem(title: "💩 อุนจิ (เม็ดโกโก้ครั้นช์)", action: #selector(doPoop), keyEquivalent: "")
        poopItem.target = self
        trickMenu.addItem(poopItem)

        let peeItem = NSMenuItem(title: "💧 ฉี่ (คลิกเช็ดทำความสะอาดได้)", action: #selector(doPee), keyEquivalent: "")
        peeItem.target = self
        trickMenu.addItem(peeItem)

        trickMenu.addItem(.separator())

        let mutualItem = NSMenuItem(title: "💋 คลอเคลียเลียหัวให้กัน", action: #selector(doMutualGroom), keyEquivalent: "")
        mutualItem.target = self
        trickMenu.addItem(mutualItem)

        let boopItem = NSMenuItem(title: "👃 ดมจมูกทักทายกัน", action: #selector(doNoseBoop), keyEquivalent: "")
        boopItem.target = self
        trickMenu.addItem(boopItem)

        let courtItem = NSMenuItem(title: "💞 อาการติดสัตว์วิ่งวน + ขี่หลัง!", action: #selector(doCourtship), keyEquivalent: "")
        courtItem.target = self
        trickMenu.addItem(courtItem)

        let piggyItem = NSMenuItem(title: "💕 เฟอกี้ขี่หลังฟองดู!", action: #selector(doPiggyback), keyEquivalent: "")
        piggyItem.target = self
        trickMenu.addItem(piggyItem)

        let trickRoot = NSMenuItem(title: "🎬 สั่งท่าทางน่ารักๆ", action: nil, keyEquivalent: "")
        trickRoot.submenu = trickMenu
        menu.addItem(trickRoot)

        // --- แต่งตัว / พร็อพ 3D ---
        let dressMenu = NSMenu()

        let fondueAccMenu = NSMenu()
        for acc in BunnyAccessory.allCases {
            let item = NSMenuItem(title: acc.thaiTitle, action: #selector(selectFondueAccessory(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = acc.rawValue
            item.state = (acc == .none) ? .on : .off
            fondueAccMenu.addItem(item)
            fondueAccItems[acc] = item
        }
        let fondueAccRoot = NSMenuItem(title: "พร็อพของ ฟองดู (เทา)", action: nil, keyEquivalent: "")
        fondueAccRoot.submenu = fondueAccMenu
        dressMenu.addItem(fondueAccRoot)

        let fergieAccMenu = NSMenu()
        for acc in BunnyAccessory.allCases {
            let item = NSMenuItem(title: acc.thaiTitle, action: #selector(selectFergieAccessory(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = acc.rawValue
            item.state = (acc == .none) ? .on : .off
            fergieAccMenu.addItem(item)
            fergieAccItems[acc] = item
        }
        let fergieAccRoot = NSMenuItem(title: "พร็อพของ เฟอกี้ (ขาว)", action: nil, keyEquivalent: "")
        fergieAccRoot.submenu = fergieAccMenu
        dressMenu.addItem(fergieAccRoot)

        let dressRoot = NSMenuItem(title: "🎀 แต่งตัวให้น้อง (พร็อพ)", action: nil, keyEquivalent: "")
        dressRoot.submenu = dressMenu
        menu.addItem(dressRoot)

        menu.addItem(.separator())

        // --- การแสดงผล ---
        outlineItem = NSMenuItem(title: "✏️ กรอบเส้นตัดขอบรอบตัว (Outline)", action: #selector(toggleOutline), keyEquivalent: "o")
        outlineItem.target = self
        outlineItem.state = .on
        menu.addItem(outlineItem)

        let sizeMenu = NSMenu()
        scaleSmallItem = NSMenuItem(title: "เล็ก (75%)", action: #selector(setSmallSize), keyEquivalent: "")
        scaleSmallItem.target = self
        scaleNormalItem = NSMenuItem(title: "ปกติ (100%)", action: #selector(setNormalSize), keyEquivalent: "")
        scaleNormalItem.target = self
        scaleNormalItem.state = .on
        scaleLargeItem = NSMenuItem(title: "ใหญ่ (135%)", action: #selector(setLargeSize), keyEquivalent: "")
        scaleLargeItem.target = self
        sizeMenu.addItem(scaleSmallItem)
        sizeMenu.addItem(scaleNormalItem)
        sizeMenu.addItem(scaleLargeItem)

        let sizeRoot = NSMenuItem(title: "📏 ขนาดตัวน้อง", action: nil, keyEquivalent: "")
        sizeRoot.submenu = sizeMenu
        menu.addItem(sizeRoot)

        showFondueItem = NSMenuItem(title: "แสดง ฟองดู (สีเทา หูตก)", action: #selector(toggleFondue), keyEquivalent: "")
        showFondueItem.target = self
        showFondueItem.state = .on
        menu.addItem(showFondueItem)

        showFergieItem = NSMenuItem(title: "แสดง เฟอกี้ (สีขาว หูตกซ้าย)", action: #selector(toggleFergie), keyEquivalent: "")
        showFergieItem.target = self
        showFergieItem.state = .on
        menu.addItem(showFergieItem)

        pauseHideItem = NSMenuItem(title: "👁️ ซ่อนชั่วคราว (พักจอ)", action: #selector(toggleHide), keyEquivalent: "h")
        pauseHideItem.target = self
        menu.addItem(pauseHideItem)

        menu.addItem(.separator())

        // --- ประหยัดแบต & ตั้งค่าระบบ ---
        batterySaverItem = NSMenuItem(title: "🔋 โหมดประหยัดแบต (ลด FPS ตอนนอน)", action: #selector(toggleBatterySaver), keyEquivalent: "")
        batterySaverItem.target = self
        menu.addItem(batterySaverItem)

        hideFullscreenItem = NSMenuItem(title: "🎬 ซ่อนอัตโนมัติเมื่อเปิดแอปเต็มจอ", action: #selector(toggleHideFullscreen), keyEquivalent: "")
        hideFullscreenItem.target = self
        menu.addItem(hideFullscreenItem)

        launchAtLoginItem = NSMenuItem(title: "🚀 เปิดอัตโนมัติตอนเปิดเครื่อง Mac", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        launchAtLoginItem.target = self
        menu.addItem(launchAtLoginItem)

        menu.addItem(.separator())

        let customFolderItem = NSMenuItem(title: "📂 เปิดโฟลเดอร์โมเดล .usdz (ปรับแต่งเอง)", action: #selector(openCustomModelsFolder), keyEquivalent: "")
        customFolderItem.target = self
        menu.addItem(customFolderItem)

        let reloadModelsItem = NSMenuItem(title: "🔄 โหลดโมเดลใหม่", action: #selector(reloadModels), keyEquivalent: "")
        reloadModelsItem.target = self
        menu.addItem(reloadModelsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "ออกจาก ฟองดู & เฟอกี้", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    @objc private func dropCarrot() {
        overlayController.dropTreatAtRandomSpot(kind: .carrot)
    }

    @objc private func dropStrawberry() {
        overlayController.dropTreatAtRandomSpot(kind: .strawberry)
    }

    @objc private func dropHay() {
        overlayController.dropTreatAtRandomSpot(kind: .hay)
    }

    @objc private func toggleBall() {
        overlayController.togglePlayBall()
        playBallItem.state = overlayController.hasActiveBall ? .on : .off
    }

    @objc private func blowBubbles() {
        overlayController.spawnBubbles(count: 7)
    }

    @objc private func toggleLaserMode() {
        overlayController.laserMode.toggle()
        laserModeItem.state = overlayController.laserMode ? .on : .off
    }

    @objc private func doBinky() {
        overlayController.triggerBothBinky()
    }

    @objc private func doBeg() {
        overlayController.triggerBothBeg()
    }

    @objc private func doCuddle() {
        overlayController.triggerDuoCuddle()
    }

    @objc private func doPiggyback() {
        overlayController.triggerPiggybackPlay()
    }

    @objc private func doFlop() {
        overlayController.triggerBothFlop()
    }

    @objc private func doStretchYawn() {
        overlayController.triggerBothStretchYawn()
    }

    @objc private func doCourtship() {
        overlayController.triggerCourtshipPlay()
    }

    @objc private func doMutualGroom() {
        overlayController.triggerMutualGroom()
    }

    @objc private func doNoseBoop() {
        overlayController.triggerNoseBoop()
    }

    @objc private func doSneeze() {
        overlayController.triggerSneeze()
    }

    @objc private func doThump() {
        overlayController.triggerThump()
    }

    @objc private func doPoop() {
        overlayController.triggerPoopOrPee(isPee: false)
    }

    @objc private func doPee() {
        overlayController.triggerPoopOrPee(isPee: true)
    }

    @objc private func cleanAllMesses() {
        overlayController.cleanAllMesses()
    }

    @objc private func toggleBrushMode() {
        overlayController.brushMode.toggle()
        brushModeItem.state = overlayController.brushMode ? .on : .off
    }

    @objc private func selectFondueAccessory(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let acc = BunnyAccessory(rawValue: raw) else { return }
        overlayController.fondue.currentAccessory = acc
        for (k, item) in fondueAccItems { item.state = (k == acc) ? .on : .off }
    }

    @objc private func selectFergieAccessory(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let acc = BunnyAccessory(rawValue: raw) else { return }
        overlayController.fergie.currentAccessory = acc
        for (k, item) in fergieAccItems { item.state = (k == acc) ? .on : .off }
    }

    @objc private func toggleFollowCursor() {
        overlayController.followCursorMode.toggle()
        followCursorItem.state = overlayController.followCursorMode ? .on : .off
    }

    @objc private func toggleOutline() {
        overlayController.showOutline.toggle()
        outlineItem.state = overlayController.showOutline ? .on : .off
    }

    @objc private func setSmallSize() {
        overlayController.setScale(0.75)
        scaleSmallItem.state = .on
        scaleNormalItem.state = .off
        scaleLargeItem.state = .off
    }

    @objc private func setNormalSize() {
        overlayController.setScale(1.0)
        scaleSmallItem.state = .off
        scaleNormalItem.state = .on
        scaleLargeItem.state = .off
    }

    @objc private func setLargeSize() {
        overlayController.setScale(1.35)
        scaleSmallItem.state = .off
        scaleNormalItem.state = .off
        scaleLargeItem.state = .on
    }

    @objc private func toggleFondue() {
        overlayController.fondue.isVisible.toggle()
        showFondueItem.state = overlayController.fondue.isVisible ? .on : .off
    }

    @objc private func toggleFergie() {
        overlayController.fergie.isVisible.toggle()
        showFergieItem.state = overlayController.fergie.isVisible ? .on : .off
    }

    @objc private func toggleHide() {
        overlayController.isPausedHidden.toggle()
        pauseHideItem.state = overlayController.isPausedHidden ? .on : .off
    }

    @objc private func openCustomModelsFolder() {
        BunnyModelBuilder.ensureCustomModelsDirectory()
        NSWorkspace.shared.open(BunnyModelBuilder.customModelsDirectory)
    }

    @objc private func reloadModels() {
        overlayController.reloadCustomModels()
    }

    private func syncMenuStates() {
        brushModeItem.state = overlayController.brushMode ? .on : .off
        playBallItem.state = overlayController.hasActiveBall ? .on : .off
        laserModeItem.state = overlayController.laserMode ? .on : .off
        followCursorItem.state = overlayController.followCursorMode ? .on : .off
        outlineItem.state = overlayController.showOutline ? .on : .off
        showFondueItem.state = overlayController.fondue.isVisible ? .on : .off
        showFergieItem.state = overlayController.fergie.isVisible ? .on : .off
        pauseHideItem.state = overlayController.isPausedHidden ? .on : .off
        batterySaverItem.state = overlayController.batterySaver ? .on : .off
        hideFullscreenItem.state = overlayController.hideWhenFullscreen ? .on : .off
        launchAtLoginItem.state = (SMAppService.mainApp.status == .enabled) ? .on : .off

        let s = AppSettings.scale
        scaleSmallItem.state = (s < 0.9) ? .on : .off
        scaleNormalItem.state = (s >= 0.9 && s <= 1.15) ? .on : .off
        scaleLargeItem.state = (s > 1.15) ? .on : .off

        for (acc, item) in fondueAccItems {
            item.state = (overlayController.fondue.currentAccessory == acc) ? .on : .off
        }
        for (acc, item) in fergieAccItems {
            item.state = (overlayController.fergie.currentAccessory == acc) ? .on : .off
        }
    }

    @objc private func toggleBatterySaver() {
        overlayController.batterySaver.toggle()
        syncMenuStates()
    }

    @objc private func toggleHideFullscreen() {
        overlayController.hideWhenFullscreen.toggle()
        syncMenuStates()
    }

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "ไม่สามารถตั้งเปิดอัตโนมัติได้"
            alert.informativeText = "กรุณาย้าย FondueAndFergie.app ไปไว้ในโฟลเดอร์ Applications ก่อน แล้วลองกดใหม่อีกครั้งครับ\n(\(error.localizedDescription))"
            alert.alertStyle = .informational
            alert.runModal()
        }
        syncMenuStates()
    }

    @objc private func quitApp() {
        overlayController.saveState()
        NSApplication.shared.terminate(nil)
    }

    private func writeCustomModelsReadmeIfNeeded() {
        let readmeURL = BunnyModelBuilder.customModelsDirectory.appendingPathComponent("README.txt")
        guard !FileManager.default.fileExists(atPath: readmeURL.path) else { return }
        let text = """
        วิธีใช้โมเดล 3D (.usdz) ของคุณเองจาก Blender หรือ Tripo3D / Meshy:
        1. Export โมเดลเป็นไฟล์ .usdz
        2. ตั้งชื่อไฟล์ให้ตรงกับชื่อน้องแล้ววางในโฟลเดอร์นี้:
           - fondue.usdz  (สำหรับ ฟองดู สีเทา)
           - fergie.usdz  (สำหรับ เฟอกี้ สีขาว)
        3. กดปุ่ม "🔄 โหลดโมเดลใหม่" ในเมนูบาร์ด้านบน (ไอคอน 🐰)
        หากลบไฟล์ออก แอปจะกลับไปใช้โมเดลกระต่าย 3D ในตัวอัตโนมัติครับ
        """
        try? text.write(to: readmeURL, atomically: true, encoding: .utf8)
    }
}

// Entry point
MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
