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

    // heart
    private let heart = SCNNode()
    private let heartBody = SCNNode()
    private let lotus = SCNNode()
    private var petals: [SCNNode] = []
    private let glow = SCNNode()
    private let innerLight = SCNNode()
    private let heartMaterial = SCNMaterial()
    private var petalMaterials: [SCNMaterial] = []

    // balloon
    private let balloon = SCNNode()
    private let envelope = SCNNode()
    private let flame = SCNNode()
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
        scene.lightingEnvironment.contents = Scene3D.environmentImage()
        scene.lightingEnvironment.intensity = 1.1

        // a key light from the upper left, a soft fill, and ambient light
        let key = SCNNode(); key.light = SCNLight(); key.light!.type = .directional
        key.light!.intensity = 1100; key.light!.color = UIColor(red: 1, green: 0.96, blue: 0.92, alpha: 1)
        key.position = SCNVector3(-1, 1.4, 1.2); key.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(key)
        let fill = SCNNode(); fill.light = SCNLight(); fill.light!.type = .directional
        fill.light!.intensity = 260; fill.light!.color = UIColor(red: 0.7, green: 0.8, blue: 1, alpha: 1)
        fill.position = SCNVector3(1.2, -0.6, 0.8); fill.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(fill)
        let amb = SCNNode(); amb.light = SCNLight(); amb.light!.type = .ambient
        amb.light!.intensity = 160; amb.light!.color = UIColor(red: 0.5, green: 0.45, blue: 0.6, alpha: 1)
        scene.rootNode.addChildNode(amb)

        buildHeart()
        buildBalloon()
        heart.isHidden = true
        balloon.isHidden = true
    }

    // MARK: building

    private func buildHeart() {
        scene.rootNode.addChildNode(heart)
        if let g = Scene3D.heartMesh {
            heartBody.geometry = g
            heartMaterial.lightingModel = .physicallyBased
            heartMaterial.diffuse.contents = UIColor(red: 0.86, green: 0.22, blue: 0.34, alpha: 1)
            heartMaterial.roughness.contents = 0.34
            heartMaterial.metalness.contents = 0.0
            heartMaterial.clearCoat.contents = 0.8
            heartMaterial.clearCoatRoughness.contents = 0.08
            heartMaterial.shaderModifiers = [.surface: Scene3D.heartSurface]
            heartMaterial.setValue(0.0, forKey: "u_depth")
            heartMaterial.setValue(NSValue(scnVector3: SCNVector3Zero), forKey: "u_center")
            heartMaterial.setValue(1.0, forKey: "u_scale")
            g.materials = [heartMaterial]
        }
        heart.addChildNode(heartBody)

        // the lotus: an outer ring of eight emerald petals and an inner ring of eight rose ones,
        // tilted back behind the heart
        lotus.eulerAngles.x = -0.5
        lotus.position = SCNVector3(0, 0, -0.7)
        heart.addChildNode(lotus)
        for layer in 0..<2 {
            let m = SCNMaterial()
            m.lightingModel = .physicallyBased
            m.diffuse.contents = layer == 0
                ? Scene3D.ramp([UIColor(red: 0.55, green: 0.95, blue: 0.70, alpha: 1), UIColor(red: 0.10, green: 0.55, blue: 0.42, alpha: 1), UIColor(red: 0.95, green: 0.90, blue: 0.70, alpha: 1)])
                : Scene3D.ramp([UIColor(red: 1.0, green: 0.88, blue: 0.72, alpha: 1), UIColor(red: 0.98, green: 0.55, blue: 0.62, alpha: 1), UIColor(red: 1.0, green: 0.90, blue: 0.80, alpha: 1)])
            m.emission.contents = Scene3D.ramp([UIColor(red: 1, green: 0.85, blue: 0.6, alpha: 1), UIColor(red: 0.25, green: 0.18, blue: 0.10, alpha: 1), .black])
            m.emission.intensity = 0.4
            m.roughness.contents = 0.55
            m.isDoubleSided = true
            m.transparency = 0.92
            petalMaterials.append(m)
            let geo = Scene3D.petalGeometry(width: layer == 0 ? 0.46 : 0.50)
            geo.materials = [m]
            for k in 0..<8 {
                let pivot = SCNNode()
                pivot.eulerAngles.z = Float(Double(k) / 8 * 2 * Double.pi + (layer == 1 ? Double.pi / 8 : 0) + Double.pi / 2)
                pivot.position.z = layer == 0 ? 0 : 0.08
                let p = SCNNode(geometry: geo)
                pivot.addChildNode(p)
                lotus.addChildNode(pivot)
                petals.append(p)
            }
        }

        // the glow at its center, which tightens and brightens as focus deepens
        let plane = SCNPlane(width: 1, height: 1)
        let gm = SCNMaterial()
        gm.lightingModel = .constant
        gm.diffuse.contents = Scene3D.radialImage(UIColor(red: 1, green: 0.9, blue: 0.7, alpha: 1))
        gm.blendMode = .add
        gm.writesToDepthBuffer = false
        gm.readsFromDepthBuffer = false
        plane.materials = [gm]
        glow.geometry = plane
        glow.renderingOrder = 10
        glow.position = SCNVector3(0, 0.05, 0.9)
        heart.addChildNode(glow)

        // a warm light inside, which lights the petals from within
        innerLight.light = SCNLight()
        innerLight.light!.type = .omni
        innerLight.light!.color = UIColor(red: 1, green: 0.8, blue: 0.6, alpha: 1)
        innerLight.position = SCNVector3(0, 0, -0.3)
        heart.addChildNode(innerLight)
    }

    private func buildBalloon() {
        scene.rootNode.addChildNode(balloon)
        let env = Scene3D.lathe(profile: Scene3D.envelopeProfile(), segments: 64)
        envelopeMaterial.lightingModel = .physicallyBased
        envelopeMaterial.diffuse.contents = Scene3D.goreImage()
        envelopeMaterial.roughness.contents = 0.62
        envelopeMaterial.metalness.contents = 0.0
        envelopeMaterial.emission.contents = Scene3D.ramp([.black, .black, UIColor(red: 1, green: 0.55, blue: 0.2, alpha: 1)], vertical: true)
        envelopeMaterial.emission.intensity = 0
        env.materials = [envelopeMaterial]
        envelope.geometry = env
        balloon.addChildNode(envelope)

        // the basket, wicker in the sun
        let basket = SCNBox(width: 0.38, height: 0.30, length: 0.38, chamferRadius: 0.04)
        let bm = SCNMaterial()
        bm.lightingModel = .physicallyBased
        bm.diffuse.contents = Scene3D.wickerImage()
        bm.roughness.contents = 0.85
        basket.materials = [bm]
        let bn = SCNNode(geometry: basket)
        bn.position = SCNVector3(0, -1.70, 0)
        balloon.addChildNode(bn)

        // ropes from the mouth of the envelope to the basket's corners
        let rm = SCNMaterial(); rm.lightingModel = .physicallyBased
        rm.diffuse.contents = UIColor(red: 0.85, green: 0.80, blue: 0.70, alpha: 1); rm.roughness.contents = 0.9
        for (sx, sz) in [(-1.0, -1.0), (1.0, -1.0), (-1.0, 1.0), (1.0, 1.0)] {
            let a = SCNVector3(sx * 0.17, -1.12, sz * 0.17), b = SCNVector3(sx * 0.16, -1.56, sz * 0.16)
            let len = CGFloat(sqrt(pow(b.x - a.x, 2) + pow(b.y - a.y, 2) + pow(b.z - a.z, 2)))
            let c = SCNCylinder(radius: 0.008, height: len)
            c.materials = [rm]
            let n = SCNNode(geometry: c)
            n.position = SCNVector3((a.x + b.x) / 2, (a.y + b.y) / 2, (a.z + b.z) / 2)
            n.look(at: b, up: SCNVector3(0, 0, 1), localFront: SCNVector3(0, 1, 0))
            balloon.addChildNode(n)
        }

        // the burner's flame: a soft glow, brighter with your focus
        let plane = SCNPlane(width: 1, height: 1)
        let fm = SCNMaterial()
        fm.lightingModel = .constant
        fm.diffuse.contents = Scene3D.radialImage(UIColor(red: 1, green: 0.75, blue: 0.35, alpha: 1))
        fm.blendMode = .add
        fm.writesToDepthBuffer = false
        plane.materials = [fm]
        flame.geometry = plane
        flame.position = SCNVector3(0, -1.32, 0.3)
        flame.renderingOrder = 10
        balloon.addChildNode(flame)
        burnerLight.light = SCNLight()
        burnerLight.light!.type = .omni
        burnerLight.light!.color = UIColor(red: 1, green: 0.7, blue: 0.35, alpha: 1)
        burnerLight.position = SCNVector3(0, -0.9, 0)
        balloon.addChildNode(burnerLight)
    }

    // MARK: each frame

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        lock.lock()
        let hs = heartState, bs = balloonState, size = viewSize
        lock.unlock()
        let W = Double(size.width), H = Double(size.height)
        cameraNode.camera?.orthographicScale = H / 2
        func world(_ x: Double, _ y: Double) -> SCNVector3 { SCNVector3(Float(x - W / 2), Float(H / 2 - y), 0) }

        heart.isHidden = !hs.on || hs.appear < 0.01 || hs.r < 1
        if !heart.isHidden {
            let d = hs.depth
            heart.position = world(hs.x, hs.y)
            let s = Float(hs.r)
            heart.scale = SCNVector3(s, s, s)
            heart.opacity = CGFloat(hs.appear)
            // a slow turn, so it reads as a solid thing
            heartBody.eulerAngles = SCNVector3(0.12, Float(0.22 * sin(time * 0.35)), 0)
            let beat = 1 + 0.035 * hs.pulse
            heartBody.scale = SCNVector3(beat, beat, beat)
            heartMaterial.setValue(d, forKey: "u_depth")
            let c = world(hs.x, hs.y)
            heartMaterial.setValue(NSValue(scnVector3: SCNVector3(c.x, c.y, 0)), forKey: "u_center")
            heartMaterial.setValue(hs.r, forKey: "u_scale")
            for (i, p) in petals.enumerated() {
                let k = i % 8, inner = i >= 8
                let o = hs.open[k]
                let L = inner ? 1.05 + 0.55 * o : 1.25 + 0.75 * o
                p.scale = SCNVector3(Float(L), 1, 1)
                p.eulerAngles.y = Float(-(0.25 + 0.35 * (1 - o)) * 0.6)
            }
            lotus.eulerAngles.z = Float(time * 0.04)
            for m in petalMaterials { m.emission.intensity = CGFloat(0.25 + 0.9 * d) }
            // the glow: wide and faint when you're light, tight and bright when you're deep
            let gs = Float(2.6 - 1.5 * d)
            glow.scale = SCNVector3(gs, gs, 1)
            glow.opacity = CGFloat(0.12 + 0.75 * d) * CGFloat(0.9 + 0.1 * hs.pulse)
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
            // it turns slowly as it drifts, as real balloons do
            envelope.eulerAngles.y = Float(time * 0.12)
            envelopeMaterial.emission.intensity = CGFloat(0.35 * bs.heat)
            let f = Float(0.25 + 0.55 * bs.heat)
            flame.scale = SCNVector3(f, f * 1.3, 1)
            flame.opacity = CGFloat(0.2 + 0.8 * bs.heat)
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
        let stride = 24
        let vStart = 8, vBytes = nv * stride
        let iStart = vStart + vBytes, iBytes = nf * 12
        guard data.count >= iStart + iBytes else { return nil }
        let vdata = data.subdata(in: vStart..<(vStart + vBytes))
        let pos = SCNGeometrySource(data: vdata, semantic: .vertex, vectorCount: nv, usesFloatComponents: true,
                                    componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: stride)
        let nor = SCNGeometrySource(data: vdata, semantic: .normal, vectorCount: nv, usesFloatComponents: true,
                                    componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 12, dataStride: stride)
        let el = SCNGeometryElement(data: data.subdata(in: iStart..<(iStart + iBytes)), primitiveType: .triangles,
                                    primitiveCount: nf, bytesPerIndex: 4)
        return SCNGeometry(sources: [pos, nor], elements: [el])
    }

    /// One petal of unit length along +x, cupped toward the viewer, its tip lifting.
    private static func petalGeometry(width W: Double, nu: Int = 18, nv: Int = 9) -> SCNGeometry {
        var vs: [SCNVector3] = [], ns: [SCNVector3] = [], uvs: [CGPoint] = []
        for i in 0..<nu {
            let u = Double(i) / Double(nu - 1)
            let half = W * pow(sin(Double.pi * min(1, u * 1.08)), 0.75) * (1 - 0.25 * u)
            for j in 0..<nv {
                let v = -1 + 2 * Double(j) / Double(nv - 1)
                let z = 0.30 * u * u + 0.22 * (1 - v * v) * sin(Double.pi * u)
                vs.append(SCNVector3(Float(u), Float(half * v), Float(z)))
                uvs.append(CGPoint(x: u, y: (v + 1) / 2))
            }
        }
        var idx: [Int32] = []
        for i in 0..<(nu - 1) {
            for j in 0..<(nv - 1) {
                let a = Int32(i * nv + j), b = a + 1, c = a + Int32(nv), d = c + 1
                idx += [a, c, b, b, c, d]
            }
        }
        // normals from the faces
        var acc = [SIMD3<Float>](repeating: .zero, count: vs.count)
        for t in stride(from: 0, to: idx.count, by: 3) {
            let p0 = SIMD3<Float>(vs[Int(idx[t])].x, vs[Int(idx[t])].y, vs[Int(idx[t])].z)
            let p1 = SIMD3<Float>(vs[Int(idx[t + 1])].x, vs[Int(idx[t + 1])].y, vs[Int(idx[t + 1])].z)
            let p2 = SIMD3<Float>(vs[Int(idx[t + 2])].x, vs[Int(idx[t + 2])].y, vs[Int(idx[t + 2])].z)
            let n = cross(p1 - p0, p2 - p0)
            for k in 0..<3 { acc[Int(idx[t + k])] += n }
        }
        for a in acc {
            var n = simd_normalize(a)
            if n.z < 0 { n = -n }
            ns.append(SCNVector3(n.x, n.y, n.z))
        }
        let g = SCNGeometry(sources: [SCNGeometrySource(vertices: vs), SCNGeometrySource(normals: ns), SCNGeometrySource(textureCoordinates: uvs)],
                            elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
        return g
    }

    /// The envelope's outline, unit radius, top at y = 1, mouth at y = -1.12: a round crown that
    /// tapers to the mouth like a real hot-air balloon.
    private static func envelopeProfile() -> [(r: Double, y: Double)] {
        var p: [(Double, Double)] = []
        for i in 0...18 {               // the crown, a quarter circle
            let a = Double(i) / 18 * Double.pi / 2
            p.append((sin(a), cos(a)))
        }
        for i in 1...20 {               // the taper down to the mouth
            let u = Double(i) / 20
            let r = 1 - (1 - 0.24) * pow(u, 1.6)
            p.append((r, -1.12 * u))
        }
        return p
    }

    private static func lathe(profile: [(r: Double, y: Double)], segments: Int) -> SCNGeometry {
        var vs: [SCNVector3] = [], ns: [SCNVector3] = [], uvs: [CGPoint] = []
        let rows = profile.count
        for i in 0..<rows {
            let (r, y) = profile[i]
            // the normal of the outline, from its neighbours
            let a = profile[max(0, i - 1)], b = profile[min(rows - 1, i + 1)]
            let dr = b.r - a.r, dy = b.y - a.y
            var nr = -dy, ny = dr
            let l = max(1e-6, hypot(nr, ny)); nr /= l; ny /= l
            if i == 0 { nr = 0; ny = 1 }
            for j in 0...segments {
                let th = Double(j) / Double(segments) * 2 * Double.pi
                vs.append(SCNVector3(Float(r * sin(th)), Float(y), Float(r * cos(th))))
                ns.append(SCNVector3(Float(nr * sin(th)), Float(ny), Float(nr * cos(th))))
                uvs.append(CGPoint(x: Double(j) / Double(segments), y: Double(i) / Double(rows - 1)))
            }
        }
        var idx: [Int32] = []
        let cols = segments + 1
        for i in 0..<(rows - 1) {
            for j in 0..<segments {
                let a = Int32(i * cols + j), b = a + 1, c = a + Int32(cols), d = c + 1
                idx += [a, c, b, b, c, d]
            }
        }
        let g = SCNGeometry(sources: [SCNGeometrySource(vertices: vs), SCNGeometrySource(normals: ns), SCNGeometrySource(textureCoordinates: uvs)],
                            elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
        return g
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

    /// The envelope's fabric: sixteen gores in teal, gold and coral, with fine seams and a band
    /// near the mouth.
    private static func goreImage() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 1024, height: 512)).image { ctx in
            let c = ctx.cgContext
            let cols = [UIColor(red: 0.12, green: 0.62, blue: 0.66, alpha: 1), UIColor(red: 0.98, green: 0.76, blue: 0.30, alpha: 1),
                        UIColor(red: 0.95, green: 0.42, blue: 0.40, alpha: 1), UIColor(red: 0.98, green: 0.76, blue: 0.30, alpha: 1)]
            let n = 16
            for i in 0..<n {
                c.setFillColor(cols[i % cols.count].cgColor)
                c.fill(CGRect(x: CGFloat(i) * 1024 / CGFloat(n), y: 0, width: 1024 / CGFloat(n) + 1, height: 512))
            }
            // the band near the mouth
            c.setFillColor(UIColor(red: 0.10, green: 0.20, blue: 0.38, alpha: 1).cgColor)
            c.fill(CGRect(x: 0, y: 512 * 0.62, width: 1024, height: 512 * 0.05))
            // seams
            c.setStrokeColor(UIColor(white: 0, alpha: 0.18).cgColor)
            c.setLineWidth(2)
            for i in 0...n {
                let x = CGFloat(i) * 1024 / CGFloat(n)
                c.move(to: CGPoint(x: x, y: 0)); c.addLine(to: CGPoint(x: x, y: 512))
            }
            for k in 1..<8 {
                let y = CGFloat(k) * 512 / 8
                c.move(to: CGPoint(x: 0, y: y)); c.addLine(to: CGPoint(x: 1024, y: y))
            }
            c.strokePath()
            // a faint weave in the fabric
            c.setFillColor(UIColor(white: 1, alpha: 0.04).cgColor)
            for k in 0..<400 {
                let x = CGFloat((k * 97) % 1024), y = CGFloat((k * 53) % 512)
                c.fill(CGRect(x: x, y: y, width: 3, height: 1))
            }
        }
    }

    private static func wickerImage() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 128, height: 128)).image { ctx in
            let c = ctx.cgContext
            c.setFillColor(UIColor(red: 0.55, green: 0.38, blue: 0.20, alpha: 1).cgColor)
            c.fill(CGRect(x: 0, y: 0, width: 128, height: 128))
            for r in 0..<16 {
                for k in 0..<8 {
                    let x = CGFloat(k * 16 + (r % 2) * 8), y = CGFloat(r * 8)
                    c.setFillColor(UIColor(red: 0.72, green: 0.52, blue: 0.30, alpha: 1).cgColor)
                    c.fillEllipse(in: CGRect(x: x + 1, y: y + 1, width: 13, height: 6))
                    c.setFillColor(UIColor(red: 0.32, green: 0.20, blue: 0.10, alpha: 0.6).cgColor)
                    c.fill(CGRect(x: x + 14, y: y, width: 2, height: 8))
                }
            }
        }
    }

    /// A soft sky for reflections: violet above, warm at the horizon, dark below.
    private static func environmentImage() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 512, height: 256)).image { ctx in
            let cg = [UIColor(red: 0.45, green: 0.50, blue: 0.85, alpha: 1).cgColor,
                      UIColor(red: 1.0, green: 0.85, blue: 0.75, alpha: 1).cgColor,
                      UIColor(red: 0.12, green: 0.08, blue: 0.16, alpha: 1).cgColor] as CFArray
            let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cg, locations: [0, 0.5, 1])!
            ctx.cgContext.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 0, y: 256), options: [])
        }
    }

    /// Light from inside the heart: a glow at its center that tightens and brightens as focus
    /// deepens, and light through its thin edges. Positions are in view space, in points.
    private static let heartSurface = """
    #pragma arguments
    float u_depth;
    float3 u_center;
    float u_scale;
    #pragma body
    float ndv = saturate(dot(_surface.normal, _surface.view));
    float2 d = (_surface.position.xy - u_center.xy) / max(u_scale, 1.0);
    d.y -= 0.05;
    float rad = 0.85 - 0.6 * u_depth;
    float core = exp(-dot(d, d) / (rad * rad)) * pow(ndv, 1.5) * (0.25 + 2.6 * u_depth);
    float rim = pow(1.0 - ndv, 1.5);
    _surface.emission.rgb += core * float3(1.0, 0.88, 0.62) + rim * float3(1.0, 0.42, 0.48) * 0.35;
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
