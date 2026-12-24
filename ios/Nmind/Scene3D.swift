import SceneKit
import simd
import SwiftUI
import UIKit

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
}

final class Scene3D: NSObject, SCNSceneRendererDelegate {
    static let shared = Scene3D()
    /// whether the heart model loaded; without it Ember keeps its drawn heart
    static let heartMesh = Scene3D.heartGeometry()

    private let lock = NSLock()
    private var heartState = Heart3DState()
    private var balloonState = Balloon3DState()
    private var viewSize = CGSize(width: 440, height: 956)

    func setHeart(_ s: Heart3DState) { lock.lock(); heartState = s; lock.unlock() }
    func setBalloon(_ s: Balloon3DState) { lock.lock(); balloonState = s; lock.unlock() }
    func setSize(_ s: CGSize) { lock.lock(); viewSize = s; lock.unlock() }
    func off() { lock.lock(); heartState.on = false; balloonState.on = false; lock.unlock() }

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

    // heart: a translucent shell round an inner heart of light, a glow at the core, two rings
    // of light circling it, and eight petals lit from within
    private let heart = SCNNode()
    private let shell = SCNNode(), innerHeart = SCNNode()
    private let lotus = SCNNode()
    private var petals: [SCNNode] = []
    private let glow = SCNNode()
    private let ringA = SCNNode(), ringB = SCNNode()
    private let innerLight = SCNNode()
    private let innerMaterial = SCNMaterial()
    private let petalMaterial = SCNMaterial()

    // balloon
    private let balloon = SCNNode()
    private let envelope = SCNNode()
    private let rig = SCNNode()
    private let flame = SCNNode(), flameCone = SCNNode()
    private let envelopeMaterial = SCNMaterial()
    private let burnerLight = SCNNode()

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
        heart.isHidden = true
        balloon.isHidden = true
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
        if let g = Scene3D.heartMesh {
            // the inner heart: smaller, lit from inside, its light gathering to the middle as focus deepens
            let gi = g.copy() as! SCNGeometry
            innerMaterial.lightingModel = .physicallyBased
            innerMaterial.diffuse.contents = UIColor(red: 0.35, green: 0.05, blue: 0.12, alpha: 1)
            innerMaterial.roughness.contents = 0.6
            innerMaterial.metalness.contents = 0.0
            innerMaterial.shaderModifiers = [.surface: Scene3D.innerSurface]
            innerMaterial.setValue(0.0, forKey: "u_depth")
            gi.materials = [innerMaterial]
            innerHeart.geometry = gi
            innerHeart.scale = SCNVector3(0.62, 0.62, 0.62)
            innerHeart.renderingOrder = 1
            heart.addChildNode(innerHeart)

            // the shell: translucent rose, clear in the middle and denser toward its edges, with one
            // broad, soft highlight
            let gs = g.copy() as! SCNGeometry
            let sm = SCNMaterial()
            sm.lightingModel = .physicallyBased
            sm.diffuse.contents = UIColor(red: 0.90, green: 0.28, blue: 0.42, alpha: 1)
            sm.roughness.contents = 0.5
            sm.metalness.contents = 0.0
            sm.blendMode = .alpha
            sm.writesToDepthBuffer = false
            sm.shaderModifiers = [.fragment: Scene3D.shellFragment]
            gs.materials = [sm]
            shell.geometry = gs
            shell.renderingOrder = 8
            heart.addChildNode(shell)
        }

        // the lotus: eight rounded petals, tilted back behind the heart
        lotus.eulerAngles.x = -0.55
        lotus.position = SCNVector3(0, -0.02, -0.75)
        heart.addChildNode(lotus)
        petalMaterial.lightingModel = .physicallyBased
        petalMaterial.diffuse.contents = Scene3D.ramp([UIColor(red: 0.45, green: 0.92, blue: 0.70, alpha: 1), UIColor(red: 0.12, green: 0.55, blue: 0.45, alpha: 1)])
        petalMaterial.emission.contents = Scene3D.ramp([UIColor(red: 1, green: 0.88, blue: 0.65, alpha: 1), UIColor(red: 0.2, green: 0.15, blue: 0.08, alpha: 1), .black])
        petalMaterial.emission.intensity = 0.4
        petalMaterial.roughness.contents = 0.5
        petalMaterial.isDoubleSided = true
        petalMaterial.transparency = 0.82
        petalMaterial.shaderModifiers = [.surface: Scene3D.petalSurface]
        let geo = Scene3D.petalGeometry(width: 0.50)
        geo.materials = [petalMaterial]
        for k in 0..<8 {
            let pivot = SCNNode()
            pivot.eulerAngles.z = Float(Double(k) / 8 * 2 * Double.pi + Double.pi / 2)
            let p = SCNNode(geometry: geo)
            pivot.addChildNode(p)
            lotus.addChildNode(pivot)
            petals.append(p)
        }

        // two thin rings of light circling the heart, tilted, slowly turning
        for (node, r, color) in [(ringA, 1.32, UIColor(red: 0.65, green: 1.0, blue: 0.85, alpha: 1)),
                                 (ringB, 1.22, UIColor(red: 1.0, green: 0.85, blue: 0.75, alpha: 1))] {
            let torus = SCNTorus(ringRadius: CGFloat(r), pipeRadius: 0.012)
            torus.ringSegmentCount = 96
            torus.pipeSegmentCount = 8
            let m = SCNMaterial()
            m.lightingModel = .constant
            m.diffuse.contents = color
            m.blendMode = .add
            m.writesToDepthBuffer = false
            torus.materials = [m]
            node.geometry = torus
            node.renderingOrder = 9
            heart.addChildNode(node)
        }

        // the glow at the core: wide and soft when you're light, tight and bright when you're deep
        let plane = SCNPlane(width: 1, height: 1)
        let gm = SCNMaterial()
        gm.lightingModel = .constant
        gm.diffuse.contents = Scene3D.radialImage(UIColor(red: 1, green: 0.88, blue: 0.65, alpha: 1))
        gm.blendMode = .add
        gm.writesToDepthBuffer = false
        gm.readsFromDepthBuffer = false
        plane.materials = [gm]
        glow.geometry = plane
        glow.renderingOrder = 10
        glow.position = SCNVector3(0, 0.05, 0.8)
        heart.addChildNode(glow)

        // a warm light inside, which lights the petals from within
        innerLight.light = SCNLight()
        innerLight.light!.type = .omni
        innerLight.light!.color = UIColor(red: 1, green: 0.8, blue: 0.6, alpha: 1)
        innerLight.position = SCNVector3(0, 0, -0.3)
        heart.addChildNode(innerLight)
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
        let hs = heartState, bs = balloonState, size = viewSize
        lock.unlock()
        let W = Double(size.width), H = Double(size.height)
        cameraNode.camera?.orthographicScale = H / 2
        func world(_ x: Double, _ y: Double) -> SCNVector3 { SCNVector3(Float(x - W / 2), Float(H / 2 - y), 0) }
        if bs.on { setLook(balloon: true) } else if hs.on { setLook(balloon: false) }

        heart.isHidden = !hs.on || hs.appear < 0.01 || hs.r < 1
        if !heart.isHidden {
            let d = hs.depth
            heart.position = world(hs.x, hs.y)
            let s = Float(hs.r)
            heart.scale = SCNVector3(s, s, s)
            heart.opacity = CGFloat(hs.appear)
            // a slow turn, so it reads as a solid thing, and a soft beat
            let turn = SCNVector3(0.12, Float(0.25 + 0.2 * sin(time * 0.35)), 0)
            let beat = Float(1 + 0.035 * hs.pulse)
            shell.eulerAngles = turn
            shell.scale = SCNVector3(beat, beat, beat)
            innerHeart.eulerAngles = turn
            let ib = 0.62 * Float(1 + 0.05 * hs.pulse)
            innerHeart.scale = SCNVector3(ib, ib, ib)
            innerMaterial.setValue(d, forKey: "u_depth")
            for (i, p) in petals.enumerated() {
                let o = hs.open[i % 8]
                p.scale = SCNVector3(Float(1.15 + 0.45 * o), 1, 1)
            }
            lotus.eulerAngles.z = Float(time * 0.05)
            petalMaterial.emission.intensity = CGFloat(0.3 + 1.0 * d)
            ringA.eulerAngles = SCNVector3(1.15, 0.35, Float(time * 0.3))
            ringB.eulerAngles = SCNVector3(1.25, -0.55, Float(-time * 0.2))
            ringA.opacity = CGFloat(0.35 + 0.6 * d)
            ringB.opacity = CGFloat(0.28 + 0.55 * d)
            let gs = Float(2.2 - 1.4 * d)
            glow.scale = SCNVector3(gs, gs, 1)
            glow.opacity = CGFloat(0.15 + 0.8 * d) * CGFloat(0.9 + 0.1 * hs.pulse)
            innerLight.light?.intensity = CGFloat(150 + 1800 * d)
            innerLight.light?.attenuationStartDistance = CGFloat(hs.r * 0.5)
            innerLight.light?.attenuationEndDistance = CGFloat(hs.r * 3.5)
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

    /// One petal of unit length along +x, with a soft rounded tip, cupped toward the viewer.
    private static func petalGeometry(width W: Double, nu: Int = 34, nv: Int = 17) -> SCNGeometry {
        var grid: [SIMD3<Float>] = [], uvs: [CGPoint] = []
        for i in 0..<nu {
            let u = Double(i) / Double(nu - 1)
            let half = W * pow(sin(Double.pi * u), 0.5) * (1 - 0.18 * u)
            for j in 0..<nv {
                let v = -1 + 2 * Double(j) / Double(nv - 1)
                let z = 0.30 * u * u + 0.20 * (1 - v * v) * sin(Double.pi * u)
                grid.append(SIMD3<Float>(Float(u), Float(half * v), Float(z)))
                uvs.append(CGPoint(x: u, y: (v + 1) / 2))
            }
        }
        return gridGeometry(grid, uvs: uvs, rows: nu, cols: nv, wrap: false, facing: SIMD3<Float>(0, 0, 1))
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

    // MARK: images made in code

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
    private static func goreImage() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 2048, height: 1024)).image { ctx in
            let c = ctx.cgContext
            let W: CGFloat = 2048, H: CGFloat = 1024
            let cols = [UIColor(red: 0.10, green: 0.58, blue: 0.64, alpha: 1), UIColor(red: 0.98, green: 0.76, blue: 0.30, alpha: 1),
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

    /// The inner heart's own light: rose at its edges, warm gold gathering to the middle, brighter
    /// as focus deepens.
    private static let innerSurface = """
    #pragma arguments
    float u_depth;
    #pragma body
    float ndv = saturate(dot(_surface.normal, _surface.view));
    float3 rose = float3(0.95, 0.30, 0.40) * (0.25 + 0.55 * ndv) * (0.6 + 0.6 * u_depth);
    float3 gold = float3(1.0, 0.80, 0.60) * pow(ndv, 4.0) * (0.35 + 1.4 * u_depth);
    _surface.emission.rgb += rose + gold;
    """

    /// The shell: nearly clear where you look straight through it, denser and brighter toward its
    /// edges, so the inner heart's light shows through.
    private static let shellFragment = """
    #pragma transparent
    #pragma body
    float ndv = saturate(dot(_surface.normal, _surface.view));
    float fres = pow(1.0 - ndv, 2.0);
    float a = clamp(0.12 + 0.70 * fres, 0.0, 0.9);
    float3 rim = float3(1.0, 0.62, 0.70) * fres * 1.1;
    _output.color = float4((_output.color.rgb * 0.55 + rim) * a, a);
    """

    /// Petals glow softly at their edges.
    private static let petalSurface = """
    #pragma body
    float ndv = abs(dot(_surface.normal, _surface.view));
    _surface.emission.rgb += pow(1.0 - ndv, 2.0) * float3(0.45, 0.95, 0.75) * 0.8;
    """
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
