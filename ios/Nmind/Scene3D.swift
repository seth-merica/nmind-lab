import SceneKit
import simd
import SwiftUI
import UIKit
import Metal
import CoreImage

// The 3D layer: a real 3D heart center (Ember) and a real 3D balloon (Big Sur), lit by real lights
// and drawn by SceneKit over the 2D scene. The 2D scene still runs the game: each frame it hands
// this layer where the heart or the balloon is, how big, and how deep your focus is. Everything
// here is made in code or from HeartMesh.bin, a model made for Nmind, so nothing needs a licence.

struct Heart3DState {
    var on = false
    var x = 0.0, y = 0.0, r = 0.0        // screen points: centre and core radius
    var depth = 0.0                      // how deep focus is now, 0 to 1
    var open = [Double](repeating: 0.3, count: 8)
    var pulse = 0.0
    var appear = 1.0
}

struct Balloon3DState {
    var on = false
    var x = 0.0, y = 0.0, R = 0.0        // screen points: envelope centre and radius
    var tilt = 0.0
    var heat = 0.0
    var appear = 1.0
    /// the place's light: 0 clear daylight, 1 the last light after sunset
    var light = 0.0
}

final class Scene3D: NSObject, SCNSceneRendererDelegate {
    static let shared = Scene3D()
    /// whether the heart model loaded; without it Ember keeps its drawn heart
    static let heartMesh = Scene3D.heartGeometry()

    private let lock = NSLock()
    private var heartState = Heart3DState()
    private var balloonState = Balloon3DState()
    private var leadState = Balloon3DState()
    private var viewSize = CGSize(width: 440, height: 956)

    func setHeart(_ s: Heart3DState) { lock.lock(); heartState = s; lock.unlock() }
    func setBalloon(_ s: Balloon3DState) { lock.lock(); balloonState = s; lock.unlock() }
    /// the lead balloon in Bay at Dusk: the same balloon in sunset colours
    func setLead(_ s: Balloon3DState) { lock.lock(); leadState = s; lock.unlock() }
    func setSize(_ s: CGSize) { lock.lock(); viewSize = s; lock.unlock() }
    func off() { lock.lock(); heartState.on = false; balloonState.on = false; leadState.on = false; lock.unlock() }

    let scene = SCNScene()
    private let cameraNode = SCNNode()
    private let key = SCNNode(), fill = SCNNode(), ambient = SCNNode()
    private var lookIsBalloon: Bool?
    private let heartEnv = Scene3D.environmentImage(top: UIColor(red: 0.45, green: 0.50, blue: 0.85, alpha: 1),
                                                    mid: UIColor(red: 1.0, green: 0.82, blue: 0.80, alpha: 1),
                                                    bottom: UIColor(red: 0.12, green: 0.08, blue: 0.16, alpha: 1))
    private let skyEnv = Scene3D.environmentImage(top: UIColor(red: 0.40, green: 0.60, blue: 0.92, alpha: 1),
                                                  mid: UIColor(red: 0.90, green: 0.92, blue: 0.96, alpha: 1),
                                                  bottom: UIColor(red: 0.75, green: 0.62, blue: 0.48, alpha: 1))

    // heart: points of light that gather into a rounded heart, a lotus of light that opens
    // beneath it, and a glow at its center that tightens as focus deepens
    private let heart = SCNNode(), heartBody = SCNNode()
    private let pointsNode = SCNNode(), halo = SCNNode()
    private let pointMaterial = SCNMaterial()
    private var pointBuffer: MTLBuffer?
    private var heartPoints = HeartPoints(heart: [], cloud: [], phase: [], colors: [])
    private var gather = 0.0, lastTime = 0.0
    private let lotus = SCNNode()
    private var lotusLifts: [(SCNNode, Int)] = []
    private var petalMaterials: [SCNMaterial] = []
    private let glow = SCNNode()

    // balloon
    private let balloon = SCNNode()
    private let envelope = SCNNode()
    private let rig = SCNNode()
    private let flame = SCNNode(), flameCone = SCNNode()
    private let envelopeMaterial = SCNMaterial()
    private let burnerLight = SCNNode()
    // the lead balloon: a copy with its own envelope colours
    private var lead = SCNNode()
    private var leadEnvelope = SCNNode()
    private let leadMaterial = SCNMaterial()

    private override init() {
        super.init()
        let cam = SCNCamera()
        cam.usesOrthographicProjection = true
        cam.zNear = 1
        cam.zFar = 6000
        cameraNode.camera = cam
        cameraNode.position = SCNVector3(0, 0, 3000)
        scene.rootNode.addChildNode(cameraNode)
        scene.background.contents = UIColor.clear

        key.light = SCNLight(); key.light!.type = .directional
        scene.rootNode.addChildNode(key)
        fill.light = SCNLight(); fill.light!.type = .directional
        scene.rootNode.addChildNode(fill)
        ambient.light = SCNLight(); ambient.light!.type = .ambient
        scene.rootNode.addChildNode(ambient)
        setLook(balloon: false)

        buildHeart()
        buildBalloon()
        buildLead()
        heart.isHidden = true
        balloon.isHidden = true
        lead.isHidden = true
    }

    /// The heart sits in the dark void, lit from the upper left; the balloon sits in daylight, with
    /// the sun from the right, sky light from above and warm light bounced up from the land.
    private func setLook(balloon b: Bool) {
        guard lookIsBalloon != b else { return }
        lookIsBalloon = b
        if b {
            key.light!.intensity = 1200; key.light!.color = UIColor(red: 1, green: 0.95, blue: 0.86, alpha: 1)
            key.position = SCNVector3(1.0, 0.75, 0.75)
            fill.light!.intensity = 420; fill.light!.color = UIColor(red: 0.62, green: 0.72, blue: 0.95, alpha: 1)
            fill.position = SCNVector3(-0.6, -0.4, 1.0)
            ambient.light!.intensity = 420; ambient.light!.color = UIColor(red: 0.62, green: 0.72, blue: 0.90, alpha: 1)
            scene.lightingEnvironment.contents = skyEnv
            scene.lightingEnvironment.intensity = 1.4
        } else {
            key.light!.intensity = 900; key.light!.color = UIColor(red: 1, green: 0.96, blue: 0.92, alpha: 1)
            key.position = SCNVector3(-0.5, 0.8, 0.6)
            fill.light!.intensity = 220; fill.light!.color = UIColor(red: 0.7, green: 0.8, blue: 1, alpha: 1)
            fill.position = SCNVector3(1.2, -0.6, 0.8)
            ambient.light!.intensity = 140; ambient.light!.color = UIColor(red: 0.5, green: 0.42, blue: 0.6, alpha: 1)
            scene.lightingEnvironment.contents = heartEnv
            scene.lightingEnvironment.intensity = 1.0
        }
        key.look(at: SCNVector3Zero)
        fill.look(at: SCNVector3Zero)
    }

    // MARK: building the heart

    private func buildHeart() {
        scene.rootNode.addChildNode(heart)
        heart.addChildNode(heartBody)

        // a soft heart-shaped glow behind the points, which fills in as they gather
        let hp = SCNPlane(width: 2.9, height: 2.9)
        let hm = SCNMaterial()
        hm.lightingModel = .constant
        hm.diffuse.contents = Scene3D.heartHaloImage()
        hm.blendMode = .add
        hm.writesToDepthBuffer = false
        hm.readsFromDepthBuffer = false
        hp.materials = [hm]
        halo.geometry = hp
        halo.position = SCNVector3(0, -0.02, -0.7)
        halo.renderingOrder = 2
        heartBody.addChildNode(halo)

        // the heart itself: thousands of points of light that drift as a loose cloud when you're
        // light and gather into a rounded heart as you go deeper
        let pts = HeartPoints.make(count: HeartPoints.count)
        heartPoints = pts
        if let dev = MTLCreateSystemDefaultDevice(),
           let buf = dev.makeBuffer(length: pts.heart.count * MemoryLayout<SIMD3<Float>>.stride, options: .storageModeShared) {
            pointBuffer = buf
            let src = SCNGeometrySource(buffer: buf, vertexFormat: .float3, semantic: .vertex, vertexCount: pts.heart.count,
                                        dataOffset: 0, dataStride: MemoryLayout<SIMD3<Float>>.stride)
            let colors = SCNGeometrySource(data: Data(bytes: pts.colors, count: pts.colors.count * MemoryLayout<SIMD4<Float>>.stride),
                                           semantic: .color, vectorCount: pts.colors.count, usesFloatComponents: true,
                                           componentsPerVector: 4, bytesPerComponent: 4, dataOffset: 0,
                                           dataStride: MemoryLayout<SIMD4<Float>>.stride)
            let idx = (0..<Int32(pts.heart.count)).map { $0 }
            let el = SCNGeometryElement(indices: idx, primitiveType: .point)
            el.pointSize = 0.024
            el.minimumPointScreenSpaceRadius = 0.9
            el.maximumPointScreenSpaceRadius = 3.2
            let geo = SCNGeometry(sources: [src, colors], elements: [el])
            pointMaterial.lightingModel = .constant
            pointMaterial.diffuse.contents = UIColor.white
            pointMaterial.blendMode = .add
            pointMaterial.writesToDepthBuffer = false
            pointMaterial.readsFromDepthBuffer = false
            geo.materials = [pointMaterial]
            pointsNode.geometry = geo
            pointsNode.renderingOrder = 6
            heartBody.addChildNode(pointsNode)
        }

        // the lotus of light: ten emerald petals outside and five rose-gold petals inside, closed
        // like a bud when you're light, opening wide as you go deeper. They're light, not
        // solid: bright at their edges and veins and almost clear between.
        lotus.position = SCNVector3(0, -1.0, -0.05)
        heart.addChildNode(lotus)
        let outerImg = Scene3D.petalLightImage(base: UIColor(red: 1.0, green: 0.86, blue: 0.55, alpha: 1),
                                              tip: UIColor(red: 0.30, green: 0.95, blue: 0.72, alpha: 1))
        let innerImg = Scene3D.petalLightImage(base: UIColor(red: 1.0, green: 0.86, blue: 0.60, alpha: 1),
                                              tip: UIColor(red: 1.0, green: 0.52, blue: 0.62, alpha: 1))
        for (ring, n, L, Wd, off) in [(0, 10, 1.45, 0.50, 0.0), (1, 5, 1.10, 0.48, Double.pi / 5)] {
            let geo = Scene3D.lotusPetal(length: L, width: Wd, cup: 0.26)
            let m = SCNMaterial()
            m.lightingModel = .constant
            m.diffuse.contents = ring == 0 ? outerImg : innerImg
            m.blendMode = .add
            m.isDoubleSided = true
            m.writesToDepthBuffer = false
            m.readsFromDepthBuffer = false
            geo.materials = [m]
            petalMaterials.append(m)
            for k in 0..<n {
                let turn = SCNNode()
                turn.eulerAngles.y = Float(Double(k) / Double(n) * 2 * Double.pi + off)
                let lift = SCNNode()
                let p = SCNNode(geometry: geo)
                p.renderingOrder = 4 + ring
                lift.addChildNode(p)
                turn.addChildNode(lift)
                lotus.addChildNode(turn)
                lotusLifts.append((lift, ring))
            }
        }

        // the glow at the heart's center: wide and soft when you're light, tight and bright when deep
        let plane = SCNPlane(width: 1, height: 1)
        let gm = SCNMaterial()
        gm.lightingModel = .constant
        gm.diffuse.contents = Scene3D.radialImage(UIColor(red: 1, green: 0.90, blue: 0.72, alpha: 1))
        gm.blendMode = .add
        gm.writesToDepthBuffer = false
        gm.readsFromDepthBuffer = false
        plane.materials = [gm]
        glow.geometry = plane
        glow.renderingOrder = 10
        glow.position = SCNVector3(0, 0.05, 0.6)
        heartBody.addChildNode(glow)
    }

    // MARK: building the balloon

    private func buildBalloon() {
        scene.rootNode.addChildNode(balloon)
        let env = Scene3D.lathe(profile: Scene3D.envelopeProfile(), segments: 96, gores: 16, bulge: 0.035)
        envelopeMaterial.lightingModel = .physicallyBased
        envelopeMaterial.diffuse.contents = Scene3D.goreImage()
        envelopeMaterial.roughness.contents = 0.7
        envelopeMaterial.metalness.contents = 0.0
        // the burner's light glowing through the lower fabric
        envelopeMaterial.emission.contents = Scene3D.ramp([.black, .black, .black, UIColor(red: 1, green: 0.55, blue: 0.22, alpha: 1)], vertical: true)
        envelopeMaterial.emission.intensity = 0
        // soft creases down each gore and a little sheen, as real envelope fabric has
        envelopeMaterial.normal.contents = Scene3D.foldNormals()
        envelopeMaterial.normal.intensity = 0.55
        envelopeMaterial.roughness.contents = 0.62
        env.materials = [envelopeMaterial]
        envelope.geometry = env
        balloon.addChildNode(envelope)

        // the skirt below the mouth
        let skirt = Scene3D.lathe(profile: [(0.24, -1.12), (0.215, -1.20), (0.20, -1.28)], segments: 48, gores: 16, bulge: 0)
        let km = SCNMaterial(); km.lightingModel = .physicallyBased
        km.diffuse.contents = UIColor(red: 0.12, green: 0.22, blue: 0.36, alpha: 1); km.roughness.contents = 0.8
        km.isDoubleSided = true
        skirt.materials = [km]
        envelope.addChildNode(SCNNode(geometry: skirt))

        balloon.addChildNode(rig)
        let by0 = -1.88, bh = 0.30, bw = 0.40
        // the basket: woven wicker, with a padded leather rim
        let basket = SCNBox(width: CGFloat(bw), height: CGFloat(bh), length: CGFloat(bw), chamferRadius: 0.02)
        let bm = SCNMaterial()
        bm.lightingModel = .physicallyBased
        bm.diffuse.contents = Scene3D.wickerImage()
        bm.roughness.contents = 0.9
        basket.materials = [bm]
        let bn = SCNNode(geometry: basket)
        bn.position = SCNVector3(0, by0 + bh / 2, 0)
        rig.addChildNode(bn)
        let rim = SCNBox(width: CGFloat(bw + 0.04), height: 0.05, length: CGFloat(bw + 0.04), chamferRadius: 0.02)
        let lm = SCNMaterial(); lm.lightingModel = .physicallyBased
        lm.diffuse.contents = UIColor(red: 0.30, green: 0.17, blue: 0.09, alpha: 1); lm.roughness.contents = 0.45
        rim.materials = [lm]
        let rn = SCNNode(geometry: rim); rn.position = SCNVector3(0, by0 + bh + 0.02, 0)
        rig.addChildNode(rn)

        // the burner: four steel uprights from the basket to a steel burner, and its flame
        let steel = SCNMaterial(); steel.lightingModel = .physicallyBased
        steel.diffuse.contents = UIColor(red: 0.78, green: 0.78, blue: 0.80, alpha: 1)
        steel.metalness.contents = 1.0; steel.roughness.contents = 0.3
        for (sx, sz) in [(-1.0, -1.0), (1.0, -1.0), (-1.0, 1.0), (1.0, 1.0)] {
            rig.addChildNode(Scene3D.rod(from: SCNVector3(sx * 0.17, by0 + bh + 0.04, sz * 0.17),
                                         to: SCNVector3(sx * 0.07, -1.36, sz * 0.07), radius: 0.010, material: steel))
        }
        let burner = SCNCylinder(radius: 0.075, height: 0.08)
        burner.materials = [steel]
        let bu = SCNNode(geometry: burner); bu.position = SCNVector3(0, -1.36, 0)
        rig.addChildNode(bu)

        // rigging: eight lines from the load tapes at the mouth down to the basket's rim
        let rope = SCNMaterial(); rope.lightingModel = .physicallyBased
        rope.diffuse.contents = UIColor(red: 0.80, green: 0.76, blue: 0.66, alpha: 1); rope.roughness.contents = 0.9
        for k in 0..<8 {
            let th = Double(k) / 8 * 2 * Double.pi + Double.pi / 8
            let a = SCNVector3(0.24 * sin(th), -1.12, 0.24 * cos(th))
            let b = SCNVector3((sin(th) > 0 ? 1.0 : -1.0) * 0.19, by0 + bh + 0.04, (cos(th) > 0 ? 1.0 : -1.0) * 0.19)
            rig.addChildNode(Scene3D.rod(from: a, to: b, radius: 0.006, material: rope))
        }

        // the flame: a cone of fire above the burner and a soft glow round it
        let cone = SCNCone(topRadius: 0, bottomRadius: 0.05, height: 0.16)
        let cm = SCNMaterial(); cm.lightingModel = .constant
        cm.diffuse.contents = UIColor(red: 1, green: 0.72, blue: 0.30, alpha: 1)
        cm.blendMode = .add; cm.writesToDepthBuffer = false
        cone.materials = [cm]
        flameCone.geometry = cone
        flameCone.position = SCNVector3(0, -1.24, 0)
        flameCone.renderingOrder = 9
        rig.addChildNode(flameCone)
        let plane = SCNPlane(width: 1, height: 1)
        let fm = SCNMaterial()
        fm.lightingModel = .constant
        fm.diffuse.contents = Scene3D.radialImage(UIColor(red: 1, green: 0.75, blue: 0.35, alpha: 1))
        fm.blendMode = .add
        fm.writesToDepthBuffer = false
        plane.materials = [fm]
        flame.geometry = plane
        flame.position = SCNVector3(0, -1.26, 0.3)
        flame.renderingOrder = 10
        rig.addChildNode(flame)
        burnerLight.light = SCNLight()
        burnerLight.light!.type = .omni
        burnerLight.light!.color = UIColor(red: 1, green: 0.7, blue: 0.35, alpha: 1)
        burnerLight.position = SCNVector3(0, -0.9, 0)
        balloon.addChildNode(burnerLight)
    }

    /// The lead balloon: the same balloon, its envelope in sunset gores.
    private func buildLead() {
        lead = balloon.clone()
        scene.rootNode.addChildNode(lead)
        guard let env = lead.childNodes.first(where: { $0.geometry != nil && $0.childNodes.count == 1 }) ?? lead.childNodes.first,
              let geo = env.geometry?.copy() as? SCNGeometry else { return }
        leadMaterial.lightingModel = .physicallyBased
        leadMaterial.diffuse.contents = Scene3D.goreImage(sunset: true)
        leadMaterial.normal.contents = envelopeMaterial.normal.contents
        leadMaterial.normal.intensity = 0.55
        leadMaterial.roughness.contents = 0.62
        leadMaterial.metalness.contents = 0.0
        geo.materials = [leadMaterial]
        env.geometry = geo
        leadEnvelope = env
    }

    /// A normal map of soft vertical creases: each gore pulls a little at its load tapes and
    /// ripples gently between them.
    private static func foldNormals() -> UIImage {
        let W = 512, H = 256
        var px = [UInt8](repeating: 0, count: W * H * 4)
        for y in 0..<H {
            for x in 0..<W {
                let u = Double(x) / Double(W) * 16                     // sixteen gores across
                let ph = u - floor(u)
                // the slope across the gore: a gentle bulge, with finer ripples near the tapes
                var dx = 0.55 * cos(Double.pi * ph) * 0.5
                dx += 0.18 * sin(ph * 2 * Double.pi * 3 + Double(y) * 0.05) * (1 - sin(Double.pi * ph))
                let dy = 0.06 * sin(Double(y) / Double(H) * Double.pi * 12 + u * 1.7)
                let n = simd_normalize(SIMD3<Double>(-dx, -dy, 1))
                let i = (y * W + x) * 4
                px[i] = UInt8(max(0, min(255, (n.x * 0.5 + 0.5) * 255)))
                px[i + 1] = UInt8(max(0, min(255, (n.y * 0.5 + 0.5) * 255)))
                px[i + 2] = UInt8(max(0, min(255, (n.z * 0.5 + 0.5) * 255)))
                px[i + 3] = 255
            }
        }
        let data = Data(px)
        guard let provider = CGDataProvider(data: data as CFData),
              let cg = CGImage(width: W, height: H, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: W * 4,
                               space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                               provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return UIImage() }
        return UIImage(cgImage: cg)
    }

    private static func rod(from a: SCNVector3, to b: SCNVector3, radius: CGFloat, material: SCNMaterial) -> SCNNode {
        let len = CGFloat(sqrt(pow(b.x - a.x, 2) + pow(b.y - a.y, 2) + pow(b.z - a.z, 2)))
        let c = SCNCylinder(radius: radius, height: len)
        c.radialSegmentCount = 8
        c.materials = [material]
        let n = SCNNode(geometry: c)
        n.position = SCNVector3((a.x + b.x) / 2, (a.y + b.y) / 2, (a.z + b.z) / 2)
        n.look(at: b, up: SCNVector3(0, 0, 1), localFront: SCNVector3(0, 1, 0))
        return n
    }

    // MARK: each frame

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        lock.lock()
        let hs = heartState, bs = balloonState, ls = leadState, size = viewSize
        lock.unlock()
        let W = Double(size.width), H = Double(size.height)
        cameraNode.camera?.orthographicScale = H / 2
        func world(_ x: Double, _ y: Double) -> SCNVector3 { SCNVector3(Float(x - W / 2), Float(H / 2 - y), 0) }
        if bs.on { setLook(balloon: true) } else if hs.on { setLook(balloon: false) }
        if bs.on {
            // the place's light: clear daylight, or the warm, low light of evening and dusk
            let d = CGFloat(max(0, min(1, bs.light)))
            key.light!.intensity = 1200 * (1 - 0.5 * d)
            key.light!.color = UIColor(red: 1, green: 0.95 - 0.22 * d, blue: 0.86 - 0.26 * d, alpha: 1)
            key.position = SCNVector3(1.0, Float(0.75 - 0.45 * d), 0.75)
            ambient.light!.intensity = 420 * (1 - 0.15 * d)
            ambient.light!.color = UIColor(red: 0.62 + 0.10 * d, green: 0.72 - 0.16 * d, blue: 0.90 - 0.02 * d, alpha: 1)
            fill.light!.color = UIColor(red: 0.62 + 0.20 * d, green: 0.72 - 0.12 * d, blue: 0.95 - 0.05 * d, alpha: 1)
        }

        heart.isHidden = !hs.on || hs.appear < 0.01 || hs.r < 1
        let dt = min(0.1, max(0, time - lastTime)); lastTime = time
        if !heart.isHidden {
            let d = hs.depth
            // the points gather a little behind your focus, so the heart forms and loosens softly
            gather += (d - gather) * min(1, dt / 0.6)
            let g = Float(gather)
            heart.position = world(hs.x, hs.y)
            let s = Float(hs.r)
            heart.scale = SCNVector3(s, s, s)
            heart.opacity = CGFloat(hs.appear)
            heart.eulerAngles.x = 0.22
            // a slow turn so it reads as a solid shape in space, and a soft beat
            heartBody.eulerAngles.y = Float(0.28 * sin(time * 0.3))
            let beat = Float(1 + 0.035 * hs.pulse)
            heartBody.scale = SCNVector3(beat, beat, beat)
            if let buf = pointBuffer {
                let n = heartPoints.heart.count
                let out = buf.contents().bindMemory(to: SIMD3<Float>.self, capacity: n)
                let loose: Float = 0.03 * (3 - 2 * g)
                let t = Float(time)
                heartPoints.heart.withUnsafeBufferPointer { H in
                    heartPoints.cloud.withUnsafeBufferPointer { C in
                        heartPoints.phase.withUnsafeBufferPointer { P in
                            for i in 0..<n {
                                let ph = P[i]
                                let a: Float = t * (0.3 + 0.2 * ph) + ph * 6.283
                                let hq: SIMD3<Float> = H[i] * g
                                let cq: SIMD3<Float> = C[i] * (1 - g)
                                var q: SIMD3<Float> = hq + cq
                                q.x += cos(a) * loose
                                q.z += sin(a) * loose
                                q.y += sin(t * 0.7 + ph * 12) * 0.02
                                out[i] = q
                            }
                        }
                    }
                }
            }
            pointMaterial.diffuse.intensity = CGFloat(0.55 + 0.75 * gather)
            halo.opacity = CGFloat(0.06 + 0.5 * gather) * CGFloat(0.9 + 0.1 * hs.pulse)
            // the lotus opens as you go deeper: the outer petals from a closed bud to nearly flat
            for (lift, ring) in lotusLifts {
                let e: Double = ring == 0 ? 1.30 - 0.88 * gather : 1.45 - 0.65 * gather
                lift.eulerAngles.z = Float(e)
            }
            lotus.eulerAngles.y = Float(time * 0.04)
            for m in petalMaterials { m.diffuse.intensity = CGFloat(0.35 + 0.55 * gather) }
            let gs = Float(2.4 - 1.7 * gather)
            glow.scale = SCNVector3(gs, gs, 1)
            glow.opacity = CGFloat(0.12 + 0.9 * gather) * CGFloat(0.9 + 0.1 * hs.pulse)
        }

        balloon.isHidden = !bs.on || bs.appear < 0.01 || bs.R < 1
        if !balloon.isHidden {
            balloon.position = world(bs.x, bs.y)
            let s = Float(bs.R) * Float(0.85 + 0.15 * bs.appear)
            balloon.scale = SCNVector3(s, s, s)
            balloon.opacity = CGFloat(bs.appear)
            balloon.eulerAngles.z = Float(-bs.tilt)
            // it turns slowly as it drifts, as real balloons do, the basket a little behind
            envelope.eulerAngles.y = Float(time * 0.12)
            rig.eulerAngles.y = Float(time * 0.12 * 0.3)
            envelopeMaterial.emission.intensity = CGFloat(0.55 * bs.heat)
            let f = Float(0.35 + 0.65 * bs.heat)
            flame.scale = SCNVector3(f * 0.42, f * 0.55, 1)
            flame.opacity = CGFloat(0.15 + 0.5 * bs.heat)
            flameCone.scale = SCNVector3(1, f * (0.9 + 0.1 * Float(sin(time * 7))), 1)
            flameCone.opacity = CGFloat(0.3 + 0.7 * bs.heat)
            burnerLight.light?.intensity = CGFloat(80 + 900 * bs.heat)
            burnerLight.light?.attenuationStartDistance = CGFloat(bs.R * 0.3)
            burnerLight.light?.attenuationEndDistance = CGFloat(bs.R * 1.6)
        }
        lead.isHidden = !ls.on || ls.appear < 0.01 || ls.R < 1 || !bs.on
        if !lead.isHidden {
            lead.position = world(ls.x, ls.y)
            let s = Float(ls.R)
            lead.scale = SCNVector3(s, s, s)
            lead.opacity = CGFloat(ls.appear)
            lead.eulerAngles.z = Float(-ls.tilt)
            leadEnvelope.eulerAngles.y = Float(time * 0.10 + 1.3)
        }
    }

    // MARK: geometry

    /// The heart model, made for Nmind: a rounded heart, read from HeartMesh.bin
    /// (vertex count, triangle count, then position and normal per vertex, then indices).
    private static func heartGeometry() -> SCNGeometry? {
        guard let url = Bundle.main.url(forResource: "HeartMesh", withExtension: "bin"),
              let data = try? Data(contentsOf: url), data.count > 8 else { return nil }
        let nv = Int(data.withUnsafeBytes { $0.load(fromByteOffset: 0, as: UInt32.self) })
        let nf = Int(data.withUnsafeBytes { $0.load(fromByteOffset: 4, as: UInt32.self) })
        let vstride = 24
        let vStart = 8, vBytes = nv * vstride
        let iStart = vStart + vBytes, iBytes = nf * 12
        guard data.count >= iStart + iBytes else { return nil }
        let vdata = data.subdata(in: vStart..<(vStart + vBytes))
        let pos = SCNGeometrySource(data: vdata, semantic: .vertex, vectorCount: nv, usesFloatComponents: true,
                                    componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: vstride)
        let nor = SCNGeometrySource(data: vdata, semantic: .normal, vectorCount: nv, usesFloatComponents: true,
                                    componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 12, dataStride: vstride)
        let el = SCNGeometryElement(data: data.subdata(in: iStart..<(iStart + iBytes)), primitiveType: .triangles,
                                    primitiveCount: nf, bytesPerIndex: 4)
        return SCNGeometry(sources: [pos, nor], elements: [el])
    }

    /// The envelope's outline, unit radius, top at y = 1, mouth at y = -1.12: a round crown that
    /// tapers to the mouth like a real hot-air balloon.
    private static func envelopeProfile() -> [(Double, Double)] {
        var p: [(Double, Double)] = []
        for i in 0...23 {
            let a = Double(i) / 23 * Double.pi / 2
            p.append((sin(a), cos(a)))
        }
        for i in 1...25 {
            let u = Double(i) / 25
            p.append((1 - (1 - 0.24) * pow(u, 1.6), -1.12 * u))
        }
        return p
    }

    /// A surface of revolution. Between the load tapes each panel bulges out a little, as the
    /// gores of a real envelope do.
    private static func lathe(profile: [(Double, Double)], segments: Int, gores: Int, bulge: Double) -> SCNGeometry {
        var grid: [SIMD3<Float>] = [], uvs: [CGPoint] = []
        let rows = profile.count
        for i in 0..<rows {
            let (r, y) = profile[i]
            for j in 0...segments {
                let th = Double(j) / Double(segments) * 2 * Double.pi
                let ph = (th * Double(gores) / (2 * Double.pi)).truncatingRemainder(dividingBy: 1)
                let rr = r > 0.05 ? r * (1 + bulge * sin(Double.pi * ph)) : r
                grid.append(SIMD3<Float>(Float(rr * sin(th)), Float(y), Float(rr * cos(th))))
                uvs.append(CGPoint(x: Double(j) / Double(segments), y: Double(i) / Double(rows - 1)))
            }
        }
        return gridGeometry(grid, uvs: uvs, rows: rows, cols: segments + 1, wrap: true, facing: nil)
    }

    /// Triangles and smooth normals for a grid of points. Normals face `facing` when given,
    /// otherwise outward from the y axis.
    private static func gridGeometry(_ g: [SIMD3<Float>], uvs: [CGPoint], rows: Int, cols: Int, wrap: Bool, facing: SIMD3<Float>?) -> SCNGeometry {
        func at(_ i: Int, _ j: Int) -> SIMD3<Float> { g[max(0, min(rows - 1, i)) * cols + max(0, min(cols - 1, j))] }
        var ns: [SCNVector3] = []
        for i in 0..<rows {
            for j in 0..<cols {
                var jm = j - 1, jp = j + 1
                if wrap { if jm < 0 { jm = cols - 2 }; if jp > cols - 1 { jp = 1 } }
                let du = at(i, jp) - at(i, jm)
                let dv = at(i + 1, j) - at(i - 1, j)
                var n = simd_cross(du, dv)
                let l = simd_length(n)
                n = l > 1e-7 ? n / l : SIMD3<Float>(0, 1, 0)
                let p = at(i, j)
                let out = facing ?? SIMD3<Float>(p.x, 0, p.z)
                if simd_dot(n, out) < 0 { n = -n }
                if facing == nil && i == 0 { n = SIMD3<Float>(0, 1, 0) }
                ns.append(SCNVector3(n.x, n.y, n.z))
            }
        }
        var idx: [Int32] = []
        for i in 0..<(rows - 1) {
            for j in 0..<(cols - 1) {
                let a = Int32(i * cols + j), b = a + 1, c = a + Int32(cols), d = c + 1
                idx += [a, c, b, b, c, d]
            }
        }
        // wind the triangles to face along the normals
        if rows > 1 && cols > 1 {
            let p0 = g[0], p1 = g[cols], p2 = g[1]
            let fn = simd_cross(p1 - p0, p2 - p0)
            let n0 = SIMD3<Float>(ns[cols + 1].x, ns[cols + 1].y, ns[cols + 1].z)
            if simd_dot(fn, n0) < 0 {
                for t in stride(from: 0, to: idx.count, by: 3) { idx.swapAt(t + 1, t + 2) }
            }
        }
        let vs = g.map { SCNVector3($0.x, $0.y, $0.z) }
        return SCNGeometry(sources: [SCNGeometrySource(vertices: vs), SCNGeometrySource(normals: ns), SCNGeometrySource(textureCoordinates: uvs)],
                           elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
    }

    /// One lotus petal, lying along +x from its base with a rounded tip, its width along z and
    /// cupped upward. Tilting it up about z raises it from flat to closed.
    private static func lotusPetal(length L: Double, width W: Double, cup: Double, nu: Int = 30, nv: Int = 15) -> SCNGeometry {
        var grid: [SIMD3<Float>] = [], uvs: [CGPoint] = []
        for i in 0..<nu {
            let u = Double(i) / Double(nu - 1)
            let half = W * pow(sin(Double.pi * u), 0.5) * (1 - 0.18 * u)
            for j in 0..<nv {
                let v = -1 + 2 * Double(j) / Double(nv - 1)
                let up = cup * (1 - v * v) * sin(Double.pi * u)
                grid.append(SIMD3<Float>(Float(L * u), Float(up), Float(half * v)))
                uvs.append(CGPoint(x: u, y: (v + 1) / 2))
            }
        }
        return gridGeometry(grid, uvs: uvs, rows: nu, cols: nv, wrap: false, facing: SIMD3<Float>(0, 1, 0))
    }

    // MARK: images made in code

    /// A petal made of light: bright along its edge and its middle vein, warm where it meets the
    /// heart, nearly clear between, fading at the tip. u runs along the petal, v across it.
    private static func petalLightImage(base: UIColor, tip: UIColor) -> UIImage {
        let w = 256, h = 128
        var px = [UInt8](repeating: 0, count: w * h * 4)
        var br: CGFloat = 0, bg: CGFloat = 0, bb: CGFloat = 0, tr: CGFloat = 0, tg: CGFloat = 0, tb: CGFloat = 0, a: CGFloat = 0
        base.getRed(&br, green: &bg, blue: &bb, alpha: &a)
        tip.getRed(&tr, green: &tg, blue: &tb, alpha: &a)
        for y in 0..<h {
            let v = -1 + 2 * Double(y) / Double(h - 1)
            for x in 0..<w {
                let u = Double(x) / Double(w - 1)
                let rim: Double = pow(max(0, (abs(v) - 0.70) / 0.30), 1.5)
                let vein: Double = exp(-pow(v / 0.05, 2)) * 0.30 * (1 - u)
                let warm: Double = exp(-u * 4.0) * 0.35
                let fadeTip: Double = max(0, min(1, (1 - u) / 0.15))
                let sum: Double = 0.06 + 0.95 * rim + vein + warm
                let k: Double = min(1.0, sum * fadeTip)
                let r = Double(br) * (1 - u) + Double(tr) * u
                let g = Double(bg) * (1 - u) + Double(tg) * u
                let b = Double(bb) * (1 - u) + Double(tb) * u
                let i = (y * w + x) * 4
                px[i] = UInt8(min(255, r * k * 255)); px[i + 1] = UInt8(min(255, g * k * 255))
                px[i + 2] = UInt8(min(255, b * k * 255)); px[i + 3] = 255
            }
        }
        let cs = CGColorSpaceCreateDeviceRGB()
        let provider = CGDataProvider(data: Data(px) as CFData)!
        let cg = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: cs,
                         bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider,
                         decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
        return UIImage(cgImage: cg)
    }

    /// A soft, blurred rose heart, the glow that fills in behind the points as they gather.
    private static func heartHaloImage() -> UIImage {
        let size = CGSize(width: 256, height: 256)
        let sharp = UIGraphicsImageRenderer(size: size).image { ctx in
            UIColor.black.setFill(); ctx.fill(CGRect(origin: .zero, size: size))
            let path = UIBezierPath()
            let outline = HeartPoints.outline(steps: 240)
            for (i, p) in outline.enumerated() {
                let q = CGPoint(x: 128 + Double(p.x) * 78, y: 132 - Double(p.y) * 78)
                if i == 0 { path.move(to: q) } else { path.addLine(to: q) }
            }
            path.close()
            UIColor(red: 0.85, green: 0.30, blue: 0.42, alpha: 1).setFill()
            path.fill()
            let c = ctx.cgContext
            let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                  colors: [UIColor(red: 1, green: 0.82, blue: 0.62, alpha: 1).cgColor, UIColor(red: 1, green: 0.82, blue: 0.62, alpha: 0).cgColor] as CFArray,
                                  locations: [0, 1])!
            c.saveGState(); path.addClip()
            c.drawRadialGradient(grad, startCenter: CGPoint(x: 128, y: 124), startRadius: 0, endCenter: CGPoint(x: 128, y: 124), endRadius: 70, options: [])
            c.restoreGState()
        }
        guard let ci = CIImage(image: sharp),
              let f = CIFilter(name: "CIGaussianBlur", parameters: [kCIInputImageKey: ci, kCIInputRadiusKey: 14]),
              let out = f.outputImage,
              let cg = CIContext().createCGImage(out, from: ci.extent) else { return sharp }
        return UIImage(cgImage: cg)
    }


    private static func ramp(_ colors: [UIColor], vertical: Bool = false) -> UIImage {
        let size = vertical ? CGSize(width: 4, height: 256) : CGSize(width: 256, height: 4)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            let cg = colors.map { $0.cgColor } as CFArray
            let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cg, locations: nil)!
            ctx.cgContext.drawLinearGradient(grad, start: .zero, end: vertical ? CGPoint(x: 0, y: 256) : CGPoint(x: 256, y: 0), options: [])
        }
    }

    private static func radialImage(_ color: UIColor) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 256, height: 256)).image { ctx in
            let cg = [color.cgColor, color.withAlphaComponent(0.35).cgColor, color.withAlphaComponent(0).cgColor] as CFArray
            let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cg, locations: [0, 0.25, 1])!
            ctx.cgContext.drawRadialGradient(grad, startCenter: CGPoint(x: 128, y: 128), startRadius: 0,
                                             endCenter: CGPoint(x: 128, y: 128), endRadius: 128, options: [])
        }
    }

    /// The envelope's fabric: sixteen gores in teal, gold and coral, darker load tapes between
    /// them, fine horizontal panel seams, a navy band near the mouth and a faint weave.
    private static func goreImage(sunset: Bool = false) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 2048, height: 1024)).image { ctx in
            let c = ctx.cgContext
            let W: CGFloat = 2048, H: CGFloat = 1024
            let cols = sunset
                ? [UIColor(red: 0.88, green: 0.36, blue: 0.30, alpha: 1), UIColor(red: 0.98, green: 0.80, blue: 0.38, alpha: 1),
                   UIColor(red: 0.52, green: 0.24, blue: 0.50, alpha: 1), UIColor(red: 0.98, green: 0.80, blue: 0.38, alpha: 1)]
                : [UIColor(red: 0.10, green: 0.58, blue: 0.64, alpha: 1), UIColor(red: 0.98, green: 0.76, blue: 0.30, alpha: 1),
                   UIColor(red: 0.93, green: 0.40, blue: 0.38, alpha: 1), UIColor(red: 0.98, green: 0.76, blue: 0.30, alpha: 1)]
            let n = 16
            let gw = W / CGFloat(n)
            for i in 0..<n {
                c.setFillColor(cols[i % cols.count].cgColor)
                c.fill(CGRect(x: CGFloat(i) * gw, y: 0, width: gw + 1, height: H))
            }
            c.setFillColor(UIColor(red: 0.10, green: 0.20, blue: 0.38, alpha: 1).cgColor)
            c.fill(CGRect(x: 0, y: H * 0.80, width: W, height: H * 0.04))
            // horizontal panel seams
            c.setStrokeColor(UIColor(white: 0, alpha: 0.10).cgColor)
            c.setLineWidth(2)
            for k in 1..<12 {
                let y = CGFloat(k) * H / 12
                c.move(to: CGPoint(x: 0, y: y)); c.addLine(to: CGPoint(x: W, y: y))
            }
            c.strokePath()
            // load tapes between the gores
            c.setFillColor(UIColor(white: 0, alpha: 0.30).cgColor)
            for i in 0...n {
                c.fill(CGRect(x: CGFloat(i) * gw - 4, y: 0, width: 8, height: H))
            }
            // a faint weave
            for y in stride(from: 0, to: Int(H), by: 4) {
                c.setFillColor(UIColor(white: y % 8 == 0 ? 1 : 0, alpha: 0.025).cgColor)
                c.fill(CGRect(x: 0, y: CGFloat(y), width: W, height: 2))
            }
        }
    }

    /// Woven wicker: rows of cane over and under upright stakes.
    private static func wickerImage() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 256, height: 256)).image { ctx in
            let c = ctx.cgContext
            c.setFillColor(UIColor(red: 0.30, green: 0.19, blue: 0.09, alpha: 1).cgColor)
            c.fill(CGRect(x: 0, y: 0, width: 256, height: 256))
            let rowH: CGFloat = 9, stake: CGFloat = 18
            for r in 0..<Int(256 / rowH) + 1 {
                for k in 0..<Int(256 / stake) + 1 {
                    let x = CGFloat(k) * stake + (r % 2 == 0 ? 0 : stake / 2), y = CGFloat(r) * rowH
                    let rect = CGRect(x: x - stake / 2 + 1, y: y + 1, width: stake - 2, height: rowH - 2)
                    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                          colors: [UIColor(red: 0.50, green: 0.34, blue: 0.17, alpha: 1).cgColor,
                                                   UIColor(red: 0.80, green: 0.60, blue: 0.34, alpha: 1).cgColor,
                                                   UIColor(red: 0.48, green: 0.32, blue: 0.16, alpha: 1).cgColor] as CFArray,
                                          locations: [0, 0.45, 1])!
                    c.saveGState()
                    c.addPath(UIBezierPath(roundedRect: rect, cornerRadius: rowH / 2).cgPath)
                    c.clip()
                    c.drawLinearGradient(grad, start: CGPoint(x: rect.minX, y: rect.minY), end: CGPoint(x: rect.minX, y: rect.maxY), options: [])
                    c.restoreGState()
                }
            }
        }
    }

    private static func environmentImage(top: UIColor, mid: UIColor, bottom: UIColor) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 512, height: 256)).image { ctx in
            let cg = [top.cgColor, mid.cgColor, bottom.cgColor] as CFArray
            let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cg, locations: [0, 0.5, 1])!
            ctx.cgContext.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 0, y: 256), options: [])
        }
    }
}

/// The SceneKit view over the 2D scene. It's see-through and takes no touches.
struct Scene3DView: UIViewRepresentable {
    final class View: SCNView {
        override func layoutSubviews() {
            super.layoutSubviews()
            Scene3D.shared.setSize(bounds.size)
        }
    }

    func makeUIView(context: Context) -> SCNView {
        let v = View(frame: .zero, options: nil)
        v.scene = Scene3D.shared.scene
        v.delegate = Scene3D.shared
        v.backgroundColor = .clear
        v.isOpaque = false
        v.rendersContinuously = true
        v.antialiasingMode = .multisampling4X
        v.preferredFramesPerSecond = 60
        v.isUserInteractionEnabled = false
        v.isPlaying = true
        return v
    }

    func updateUIView(_ uiView: SCNView, context: Context) {}
}

/// The points that make Ember's heart: where each sits in the heart, where it drifts in the loose
/// cloud, its own drift phase and its color, warm white near the middle and rose toward the edge.
/// Made once, from a fixed seed, so the heart is the same every time.
struct HeartPoints {
    static let count = 5200
    var heart: [SIMD3<Float>]
    var cloud: [SIMD3<Float>]
    var phase: [Float]
    var colors: [SIMD4<Float>]

    /// A rounded heart, unit size: the classic curve eased toward a circle, most at the bottom,
    /// so it has no Valentine point.
    static func outline(steps: Int) -> [SIMD2<Float>] {
        var out: [SIMD2<Float>] = []
        out.reserveCapacity(steps)
        for i in 0..<steps {
            let a: Double = Double(i) / Double(steps) * 2 * Double.pi
            let hx: Double = pow(sin(a), 3)
            var hy: Double = 13 * cos(a)
            hy -= 5 * cos(2 * a)
            hy -= 2 * cos(3 * a)
            hy -= cos(4 * a)
            hy = (hy + 2.5) / 16
            let ox: Double = sin(a) * 0.95
            let oy: Double = cos(a) * 0.95 - 0.05
            let w: Double = 0.22 + 0.45 * pow(max(0, -hy), 1.2)
            let x: Double = hx * (1 - w) + ox * w
            let y: Double = hy * (1 - w) + oy * w
            out.append(SIMD2<Float>(Float(x), Float(y)))
        }
        return out
    }

    static func make(count n: Int) -> HeartPoints {
        var rng = SeededRandom(42)
        func gauss() -> Double {
            let u1 = max(1e-9, rng.next()), u2 = rng.next()
            return sqrt(-2 * log(u1)) * cos(2 * Double.pi * u2)
        }
        let line = outline(steps: 240)
        let path = CGMutablePath()
        for (i, p) in line.enumerated() {
            let q = CGPoint(x: Double(p.x), y: Double(p.y))
            if i == 0 { path.move(to: q) } else { path.addLine(to: q) }
        }
        path.closeSubpath()
        var heart: [SIMD3<Float>] = [], cloud: [SIMD3<Float>] = [], phase: [Float] = [], colors: [SIMD4<Float>] = []
        heart.reserveCapacity(n); cloud.reserveCapacity(n); phase.reserveCapacity(n); colors.reserveCapacity(n)
        while heart.count < n {
            let x = rng.r(-1.05, 1.05), y = rng.r(-1.05, 1.05)
            guard path.contains(CGPoint(x: x, y: y)) else { continue }
            // how far in from the outline, which sets how thick the heart is there
            var d = 9.0
            for k in stride(from: 0, to: line.count, by: 2) {
                let dx = x - Double(line[k].x), dy = y - Double(line[k].y)
                d = min(d, dx * dx + dy * dy)
            }
            let inward = min(1, sqrt(d) / 0.62)
            let thick = 0.48 * sqrt(1 - pow(1 - inward, 2))
            // most points sit near its surface, so it reads as a rounded, solid shape
            var z: Double
            if rng.next() < 0.62 {
                let sideSign: Double = rng.next() < 0.5 ? -1.0 : 1.0
                z = sideSign * thick * rng.r(0.85, 1.0)
            } else {
                z = rng.r(-1, 1) * thick
            }
            let h = SIMD3<Float>(Float(x), Float(y), Float(z))
            let spread = Float(rng.r(0.2, 0.8))
            let gx = Float(gauss() * 0.55), gy = Float(gauss() * 0.55), gz = Float(gauss() * 0.33)
            let c: SIMD3<Float> = SIMD3<Float>(gx, gy, gz) + h * spread
            heart.append(h); cloud.append(c); phase.append(Float(rng.next()))
            let fromMiddle: Float = simd_length(h - SIMD3<Float>(0, 0.05, 0))
            let warm: Float = max(0, 1 - fromMiddle)
            let warmCol: SIMD3<Float> = SIMD3<Float>(1.0, 0.86, 0.66) * warm
            let roseCol: SIMD3<Float> = SIMD3<Float>(1.0, 0.40, 0.52) * (1 - warm)
            let col: SIMD3<Float> = warmCol + roseCol
            colors.append(SIMD4<Float>(col.x * 0.55, col.y * 0.55, col.z * 0.55, 1))
        }
        return HeartPoints(heart: heart, cloud: cloud, phase: phase, colors: colors)
    }
}
