import AppKit
import SwiftUI
import CompanionCore

struct MarkerPad: View {
    let model:AppModel
    var compact = false
    private var c:Coordinator { model.coordinator }
    private func group(_ name:LocalizedStringKey, _ choices:[LaneMark]) -> some View {
        HStack(spacing:4) {
            Text(name).font(.caption.bold())
            ForEach(choices,id:\.self) { mark in
                Button {
                    c.markLane(mark)
                    model.feedback(mark.rawValue)
                } label: { Text(LocalizedStringKey(mark.rawValue.replacingOccurrences(of:"Missing ",with:"").capitalized)) }
            }
        }
    }

    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            group("Enemy JG",[.top,.mid,.bot])
            group("Missing",[.missingTop,.missingMid,.missingBot,.back])
            group("Vision",[.ward,.wardGone,.clear])
            if !compact {
                Divider()
                ForEach(Crest.allCases,id:\.self) { crest in
                    HStack {
                        Text(LocalizedStringKey(crest.rawValue)).font(.caption.bold())
                        Spacer()
                        Button("Drop") { c.markBuff(crest,.dropped); model.feedback(crest.rawValue) }
                        Button("Taken") { c.markBuff(crest,.collected); model.feedback(crest.rawValue) }
                            .disabled(c.snapshot?.localPlayerDead == true)
                        Button("Clear") { c.markBuff(crest,.clear); model.feedback("Clear") }
                    }
                }
                ForEach(c.buffReadings.filter(\.pickup),id:\.label) { timer in
                    Text(timer.label + " · " + timer.clock).monospacedDigit()
                }
                if let jungle = c.jungleIndicator { JunglerRow(status:jungle) }
                ForEach(c.laneGuide?.notes ?? [],id:\.self) { GameLabel($0).font(.caption) }
                if !model.lastControl.isEmpty { Text("✓ " + model.lastControl).foregroundStyle(LeagueTheme.teal) }
            }
        }.controlSize(.small).buttonStyle(.bordered)
            .disabled(c.liveStatus != .connected || c.snapshot?.isHowlingAbyss != false)
    }
}

/// Restrict interactive areas to the button and menu. Only the explicit edit
/// mode creates a mouse-intercepting canvas. No events are posted to the game.
final class FirstClickHost<Content:View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
}

private final class GearHandle:NSView {
    var pressed:(()->Void)?
    var moved:((CGPoint)->Void)?
    var area = CGRect.zero
    private var initial = CGPoint.zero
    private var startMouse = CGPoint.zero
    private var moving = false

    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
    override func mouseDown(with event:NSEvent) {
        initial = window?.frame.origin ?? .zero
        startMouse = NSEvent.mouseLocation
        moving = false
    }
    override func mouseDragged(with event:NSEvent) {
        let mouse = NSEvent.mouseLocation
        let dx = mouse.x-startMouse.x, dy = mouse.y-startMouse.y
        guard moving || abs(dx)+abs(dy) > 4 else { return }
        moving = true
        let point = CGPoint(x:min(max(area.minX,initial.x+dx),area.maxX-bounds.width),
                            y:min(max(area.minY,initial.y+dy),area.maxY-bounds.height))
        window?.setFrameOrigin(point)
    }
    override func mouseUp(with event:NSEvent) {
        if moving, let window { moved?(window.frame.origin) }
        else { pressed?() }
        moving = false
    }
    override func draw(_ dirtyRect:NSRect) {
        NSColor.black.withAlphaComponent(0.7).setFill()
        NSBezierPath(ovalIn:bounds.insetBy(dx:1,dy:1)).fill()
        let font = NSFont.systemFont(ofSize:21)
        let attrs:[NSAttributedString.Key:Any] = [.font:font,.foregroundColor:NSColor.white]
        let label = "⚙" as NSString
        let size = label.size(withAttributes:attrs)
        label.draw(at:CGPoint(x:(bounds.width-size.width)/2,y:(bounds.height-size.height)/2),withAttributes:attrs)
    }
}

@MainActor final class HUDControls {
    private let model:AppModel
    private let state:OverlayState
    private let gear:GamePanel
    private let handle = GearHandle()
    private let canvas:GamePanel
    private let toast:GamePanel
    private var lastToast = Date.distantPast
    private var expiry:Task<Void,Never>?
    private var key = ""
    private let side:CGFloat = 34
    private var surface:CGSize = .zero
    private var screen:UInt32 = 0

    init(model:AppModel,state:OverlayState,toggle:@escaping ()->Void) {
        self.model = model
        self.state = state
        func window(_ interactive:Bool) -> GamePanel {
            let w = GamePanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:true)
            w.configureGamePanel(interactive:interactive)
            return w
        }
        gear = window(true)
        canvas = window(false)
        toast = window(false)
        handle.pressed = toggle
        gear.contentView = handle
        handle.moved = { [weak self] point in
            guard let self else { return }
            var s = model.coordinator.settings
            var pos = HUDPlacement(x:0,y:0)
            pos.move(to:point,area:self.handle.area,size:self.gear.frame.size)
            s.gearPositions[self.key] = pos
            model.coordinator.updateSettings(s)
        }
    }

    private func layout(_ area:GameScreen.Area) -> String {
        model.coordinator.settings.layoutKey(display:area.display ?? 0,area:area.visible,
             mode:model.coordinator.snapshot?.isHowlingAbyss == true ? "ARAM" : "SR",moment:state.moment)
    }
    func detached(in area:GameScreen.Area) -> Set<OverlayModule> {
        let stored = model.coordinator.settings.hudLayouts[layout(area)] ?? [:]
        return Set(stored.keys.compactMap(OverlayModule.init(rawValue:)))
    }
    var hasVisibleCards: Bool {
        canvas.isVisible && canvas.isOnActiveSpace && !model.editingHUD &&
        !Set(state.visibleCards).isDisjoint(with: detachedCards)
    }
    private var detachedCards: Set<OverlayModule> {
        let saved = model.coordinator.settings.hudLayouts[
            model.coordinator.settings.layoutKey(display:screen,area:canvas.frame,
                mode:model.coordinator.snapshot?.isHowlingAbyss == true ? "ARAM":"SR",moment:state.moment)
        ] ?? [:]
        return Set(saved.keys.compactMap(OverlayModule.init(rawValue:)))
    }
    var hitSurface: (NSWindow,[OverlayModule])? {
        guard hasVisibleCards else { return nil }
        return (canvas,OverlayModule.allCases.reversed().filter {
            detachedCards.contains($0) && state.visibleCards.contains($0)
        })
    }

    func close() {
        for w in [gear,canvas,toast] where w.isVisible { w.orderOut(nil) }
        expiry?.cancel()
    }
    func freeze() {
        canvas.alphaValue = 0.55
        canvas.ignoresMouseEvents = true
        gear.orderOut(nil)
        toast.orderOut(nil)
    }
    func refresh(_ area:GameScreen.Area) {
        let s = model.coordinator.settings
        let rect = area.visible
        let id = area.display ?? 0
        key = "\(id)-\(Int(rect.width))x\(Int(rect.height))"
        if model.editingHUD || (s.overlayEnabled && !s.hudLayouts.isEmpty) {
            if canvas.contentView == nil || surface != rect.size || id != screen {
                screen = id
                surface = rect.size
                let v = HUDCanvas(model:model,state:state,display:id)
                let host = FirstClickHost(rootView:v)
                host.sizingOptions = []
                host.safeAreaRegions = []
                canvas.contentView = host
            }
            if canvas.frame != rect { canvas.setFrame(rect,display:true) }
            canvas.alphaValue = 1
            canvas.ignoresMouseEvents = !model.editingHUD
            if !canvas.isVisible || !canvas.isOnActiveSpace || model.editingHUD ||
                !canvas.occlusionState.contains(.visible) || area.order.position(of:canvas.windowNumber) == .behind {
                canvas.orderFrontRegardless()
            }
        } else if canvas.isVisible { canvas.orderOut(nil) }
        if s.showGear && !model.editingHUD {
            let size = CGSize(width:side,height:side)
            let safe = NSScreen.screens.first { GameScreen.displayID($0) == id }?.safeAreaInsets.top ?? 0
            let area = rect.insetBy(dx:8,dy:8)
            handle.area = area
            let origin = s.gearPositions[key]?.origin(in:area,size:size) ??
                CGPoint(x:area.maxX-side-6,y:area.maxY-side-max(38,safe))
            if !NSEvent.pressedMouseButtons.isMultiple(of:2) && gear.isVisible { return }
            gear.setFrame(CGRect(origin:origin,size:size),display:true)
            gear.orderFrontRegardless()
        } else if gear.isVisible { gear.orderOut(nil) }
        if model.controlExpires > Date(), lastToast != model.controlExpires {
            lastToast = model.controlExpires
            expiry?.cancel()
            let label = Text("✓ " + model.uiLocale.gameLabel(model.lastControl)).font(.headline).foregroundStyle(.white)
                .padding(8).background(.black.opacity(0.8),in:Capsule())
            toast.contentView = NSHostingView(rootView:label)
            toast.setFrame(CGRect(x:rect.midX-125,y:rect.maxY-120,width:250,height:40),display:true)
            toast.orderFrontRegardless()
            expiry = Task { [weak self] in
                try? await Task.sleep(for:.milliseconds(1400))
                if !Task.isCancelled { self?.toast.orderOut(nil) }
            }
        }
    }
}

private struct HUDCanvas:View {
    let model:AppModel
    let state:OverlayState
    let display:UInt32
    @State private var selected = OverlayModule.nextBuy
    @State private var situation = OverlayMoment.alive
    @State private var drag:HUDPlacement?
    @State private var resizing = false
    @State private var bottom = false
    @State private var reset = false
    private var settings: AppSettings { model.coordinator.settings }
    private var edit:Bool { model.editingHUD }
    private var moment:OverlayMoment { edit && settings.splitMoments ? situation : state.moment }
    private func key(_ rect:CGRect) -> String {
        settings.layoutKey(display:display,area:rect,mode:model.coordinator.snapshot?.isHowlingAbyss == true ? "ARAM":"SR",moment:moment)
    }
    private func save(_ value:HUDPlacement?,_ rect:CGRect) {
        var s = settings
        s.hudLayouts[key(rect),default:[:]][selected.rawValue] = value
        if s.hudLayouts[key(rect)]?.isEmpty == true { s.hudLayouts[key(rect)] = nil }
        model.coordinator.updateSettings(s)
        drag = nil
    }
    private func placement(_ card:OverlayModule,_ rect:CGRect) -> HUDPlacement {
        settings.hudLayouts[key(rect)]?[card.rawValue] ?? HUDPlacement(x:0.5,y:0.4)
    }
    private func editor(_ rect:CGRect) -> some View {
        VStack(spacing:7) {
            HStack {
                Picker("Card",selection:$selected) {
                    ForEach(OverlayModule.allCases,id:\.self) { Text(LocalizedStringKey($0.title)).tag($0) }
                }.frame(width:242)
                Picker("Profile",selection:model.setting(\.layoutProfile)) {
                    ForEach(["1","2","3"],id:\.self) { Text($0).tag($0) }
                }.frame(width:110)
                Toggle("By moment",isOn:model.setting(\.splitMoments))
                if settings.splitMoments {
                    Picker("View",selection:$situation) {
                        ForEach([OverlayMoment.alive,.tab,.shop,.dead,.start],id:\.self) {
                            Text(LocalizedStringKey($0.rawValue.capitalized)).tag($0)
                        }
                    }.frame(width:130)
                }
                Button { bottom.toggle() } label: { Image(systemName:"arrow.up.arrow.down") }
                Button("Done") { model.editingHUD = false }.buttonStyle(.borderedProminent)
            }
            HStack {
                Slider(value:Binding(get:{placement(selected,rect).factor},set:{ value in
                    var pos = placement(selected,rect)
                    pos.scale = value
                    save(pos,rect)
                }),in:0.92...1.6,step:0.02) { Text("Size") }.frame(width:180)
                Slider(value:model.setting(\.panelOpacity),in:0.6...1) { Text("Opacity") }.frame(width:170)
                Button("Reset card") { save(nil,rect) }
                if reset {
                    Button("Confirm reset",role:.destructive) {
                        var s = settings
                        s.hudLayouts = [:]
                        s.gearPositions = [:]
                        s.splitMoments = false
                        s.layoutProfile = "1"
                        s.overlayScale = AppSettings().overlayScale
                        s.panelOpacity = AppSettings().panelOpacity
                        model.coordinator.updateSettings(s)
                        reset = false
                    }
                    Button("Cancel") { reset = false }
                } else { Button("Reset positions") { reset = true } }
            }
        }.controlSize(.small).padding(10).background(LeagueTheme.navyDeep,in:RoundedRectangle(cornerRadius:12))
            .padding(.vertical,24)
    }

    @ViewBuilder private func tile(_ card:OverlayModule,_ rect:CGRect) -> some View {
        let home = placement(card,rect)
        let pos = selected == card ? drag ?? home : home
        let k = CGFloat(pos.factor)
        let size = CGSize(width:LeagueTheme.moduleWidth*k,height:min(rect.height,(state.cardHeights[card] ?? 144)*k))
        let origin = pos.origin(in:rect,size:size)
        VStack(spacing:0) {
            if state.available(card) {
                OverlayView(state:state,opposite:false,overrideScale:k).row(card,state.content)
                    .environment(\.hudScale,k).environment(\.hudOpacity,state.opacity)
            } else if edit {
                Text(LocalizedStringKey(card.title)).padding(12)
                    .frame(maxWidth:.infinity).background(LeagueTheme.navyDeep)
            }
        }.frame(width:size.width,height:size.height,alignment:.top)
            .contentShape(Rectangle())
            .onGeometryChange(for:CGRect.self) { $0.frame(in:.named("hud-panel")) } action: { frame in
                state.freeBounds[card] = frame
            }
            .overlay {
                if edit {
                    RoundedRectangle(cornerRadius:8).stroke(selected == card ? LeagueTheme.gold : LeagueTheme.teal,lineWidth:2)
                    Image(systemName:"arrow.down.right.and.arrow.up.left").padding(4)
                        .background(LeagueTheme.navyDeep).foregroundStyle(LeagueTheme.gold)
                        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomTrailing)
                }
            }
            .gesture(DragGesture(minimumDistance:0,coordinateSpace:.named("canvas")).onChanged { event in
                guard edit else { return }
                selected = card
                var next = home
                let from = home.origin(in:rect,size:size)
                if resizing || (event.startLocation.x > from.x + size.width-22 && event.startLocation.y > from.y + size.height-22) {
                    resizing = true
                    next.scale = min(1.6,max(0.92,home.factor+event.translation.width/LeagueTheme.moduleWidth))
                } else {
                    next.move(to:CGPoint(x:from.x+event.translation.width,y:from.y+event.translation.height),area:rect,size:size)
                }
                drag = next
            }.onEnded { _ in
                if let drag { save(drag,rect) }
                resizing = false
            })
            .overlay(alignment:.bottomTrailing) {
                if edit { Image(systemName:"arrow.down.right").padding(3).background(.black).allowsHitTesting(false) }
            }
            .position(x:origin.x+size.width/2,y:origin.y+size.height/2)
            .zIndex(selected == card ? 1:0)
    }
    var body:some View {
        GeometryReader { proxy in
            let rect = CGRect(origin:.zero,size:proxy.size)
            let saved = settings.hudLayouts[key(rect)] ?? [:]
            ZStack(alignment:bottom ? .bottom : .top) {
                Color.black.opacity(edit ? 0.25:0)
                ForEach(OverlayModule.allCases,id:\.self) { card in
                    if (edit && (selected == card || saved[card.rawValue] != nil)) ||
                       (!edit && state.active && state.visibleCards.contains(card) && saved[card.rawValue] != nil) {
                        tile(card,rect)
                    }
                }
                if edit { editor(rect).zIndex(3) }
            }.coordinateSpace(name:"canvas").coordinateSpace(name:"hud-panel")
        }.environment(\.locale,model.uiLocale).environment(\.colorScheme,.dark)
            .onChange(of:edit) { drag = nil; situation = state.moment }
    }
}
