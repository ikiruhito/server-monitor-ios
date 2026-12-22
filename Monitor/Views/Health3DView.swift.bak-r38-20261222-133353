import SwiftUI
import RealityKit
import Combine
import UIKit

// MARK: - AllTime 健康栏 · 3D 人物（现成 CC0 模型复用，不生成模型）
//
// 模型：Mint「Realistic Male Character」
//   来源   https://mint.gg/free-3d-models/realistic-male-character
//   授权   CC0 1.0 Universal（可商用 / 可修改 / 可再分发，无需署名）
//   规模   19,464 三角面 / 静态无骨骼 / 包内 model.usda + 3 张贴图 / Y-up
//   文件   Monitor/Resources/realistic-male-character.usdz（4,059,352 字节）
//   sha256 adfb151a92e83ca56ecd6038ffcebe13f0c5ef653f1d116199da30e5e52cc02e
//   说明   Monitor/Resources/MODEL-LICENSE.md
//
// 本面板只做「视觉示意」：体重只驱动人物横向宽度缩放，不是医学 / 体成分模型。
//
// iOS 17 真实 API 核对（不臆造）：
//   · ARView(frame:cameraMode:automaticallyConfigureSession:) 存在；用 .nonAR，不用 RealityView（iOS 18+）
//   · ARView.renderOptions 存在，但选项全是 .disable*（降质开关），默认即最高画质，所以不插入任何选项
//   · ARView.environment.background / .lighting.intensityExponent 存在
//   · ARView 在 iOS 17 没有公开的 preferredFramesPerSecond，也没有 MSAA 开关 —— 不调用
//   · MeshResource.generateCylinder 是 iOS 18 的 —— 这里改用 generateSphere + generatePlane
//   · nonAR 模式下虚拟相机固定在原点、朝 -Z，所以舞台放在 -Z 一侧并按视轴高度居中

enum Health3DModelInfo {
    static let resourceName = "realistic-male-character"
    static let resourceExtension = "usdz"
    /// 归一化后的目标身高（米）
    static let normalizedHeight: Float = 1.55
    /// 舞台（人物脚底）在世界空间的位置。
    /// nonAR 相机在原点朝 -Z：z = -2.2m（约 60° 竖向视场下可视高度约 2.5m），
    /// y = -0.775 让人物中点落在视轴上，头脚都不会被裁。
    static let stagePosition = SIMD3<Float>(0, -0.775, -2.2)
    /// 自动慢转角速度（弧度 / 秒）
    static let autoSpinSpeed: Float = 0.55
}

// MARK: - 手势代理（只允许横向拖动旋转，且不与页面纵向滚动互斥）

@MainActor
final class Health3DGestureDelegate: NSObject, UIGestureRecognizerDelegate {
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if let pan = gestureRecognizer as? UIPanGestureRecognizer, let view = pan.view {
            let v = pan.velocity(in: view)
            // 用瞬时速度判方向：横向占优才接管，纵向留给 ScrollView
            return abs(v.x) > abs(v.y) * 1.2
        }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        // 只允许同一 ARView 内的双指缩放与旋转并存；外层 ScrollView 的 pan 不得与缩放同时识别，
        // 否则双指缩放时手指的纵向分量会带动页面滚动
        guard gestureRecognizer.view === otherGestureRecognizer.view else { return false }
        return gestureRecognizer is UIPinchGestureRecognizer
            || otherGestureRecognizer is UIPinchGestureRecognizer
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        // 外层 ScrollView 的 pan 必须等我们的旋转 pan 先判定失败，纵向滚动才启动；
        // 横拖时旋转 pan 先 began，页面就不会同时滚动
        guard otherGestureRecognizer is UIPanGestureRecognizer else { return false }
        if gestureRecognizer is UIPanGestureRecognizer { return true }
        // 双指缩放时也让页面滚动等待，避免纵向分量抢走缩放；单指时缩放只有 1 个触点，不阻塞滚动
        return gestureRecognizer is UIPinchGestureRecognizer && gestureRecognizer.numberOfTouches >= 2
    }
}

// MARK: - 场景控制器（旋转/缩放状态都在这里，不进 SwiftUI state，避免每帧重算整个面板）

@MainActor
final class Health3DSceneController: ObservableObject {

    enum LoadState: Equatable {
        case loading
        case ready
        case failed(String)
    }

    /// 只有加载状态变化才发布（低频），每帧数据一律不发布
    @Published private(set) var state: LoadState = .loading

    var autoRotate: Bool = true
    private(set) var widthScale: Float = 1.0
    private(set) var isActive: Bool = true

    private weak var arView: ARView?
    private var stageAnchor: AnchorEntity?
    private var root: Entity?     // 旋转（yaw）+ 双指缩放
    private var inner: Entity?    // 体重联动：只缩 X 方向宽度
    private var updateToken: Cancellable?
    private var loadTask: Task<Void, Never>?
    /// 加载代次令牌：detached 的 Entity.load 不可取消，靠代次让过期结果作废，避免重复 install
    private var loadGeneration = 0
    private var gestureDelegate: Health3DGestureDelegate?
    private var yaw: Float = 0
    private var zoom: Float = 1.0
    private var isDragging = false
    private var didAttach = false
    private var didRequestLoad = false

    // MARK: 挂载场景

    func attach(_ arView: ARView) {
        // SwiftUI 可能复用 controller 但重建 ARView（dismantle 后重新 makeUIView）：
        // 换了实例必须拆旧舞台并重新加载模型，否则新 ARView 是空场景。
        if didAttach, self.arView === arView { return }
        if didAttach {
            updateToken?.cancel()
            updateToken = nil
            // 旧 ARView 的加载结果必须作废，否则会装进新场景
            loadTask?.cancel()
            loadTask = nil
            loadGeneration += 1
            stageAnchor?.removeFromParent()
            stageAnchor = nil
            root = nil
            inner = nil
            didRequestLoad = false
            state = .loading
        }
        didAttach = true
        self.arView = arView

        let stage = AnchorEntity(world: Health3DModelInfo.stagePosition)
        let rootEntity = Entity()
        rootEntity.name = "health3d.root"
        let innerEntity = Entity()
        innerEntity.name = "health3d.inner"
        rootEntity.addChild(innerEntity)

        // 底座：原生 MeshResource（generateCylinder 要 iOS 18，这里用压扁的球 + 平面）
        let disc = ModelEntity(
            mesh: MeshResource.generateSphere(radius: 0.36),
            materials: [SimpleMaterial(color: UIColor(white: 0.42, alpha: 0.55),
                                       roughness: 0.55,
                                       isMetallic: false)]
        )
        disc.scale = SIMD3<Float>(1, 0.05, 1)
        disc.position = SIMD3<Float>(0, 0.004, 0)
        rootEntity.addChild(disc)

        let floor = ModelEntity(
            mesh: MeshResource.generatePlane(width: 1.8, height: 1.8),
            materials: [UnlitMaterial(color: UIColor(white: 0.5, alpha: 0.10))]
        )
        floor.position = SIMD3<Float>(0, -0.004, 0)
        rootEntity.addChild(floor)

        // 光：主光 + 补光 + 顶部轮廓光（原生 DirectionalLightComponent）
        let key = Entity()
        key.components.set(DirectionalLightComponent(color: .white, intensity: 1300))
        key.look(at: SIMD3<Float>(0, 0.85, 0),
                 from: SIMD3<Float>(1.8, 2.8, 3.0),
                 relativeTo: nil)
        stage.addChild(key)

        let fill = Entity()
        fill.components.set(DirectionalLightComponent(
            color: UIColor(red: 0.82, green: 0.88, blue: 1.0, alpha: 1.0),
            intensity: 600
        ))
        fill.look(at: SIMD3<Float>(0, 0.8, 0),
                  from: SIMD3<Float>(-2.4, 1.2, 2.2),
                  relativeTo: nil)
        stage.addChild(fill)

        let rim = Entity()
        rim.components.set(DirectionalLightComponent(color: .white, intensity: 500))
        rim.look(at: SIMD3<Float>(0, 1.2, 0),
                 from: SIMD3<Float>(0, 3.0, -2.0),
                 relativeTo: nil)
        stage.addChild(rim)

        stage.addChild(rootEntity)
        arView.scene.addAnchor(stage)

        self.stageAnchor = stage
        self.root = rootEntity
        self.inner = innerEntity

        rootEntity.isEnabled = isActive
        applyTransforms()

        // 手势：单指横向拖动旋转、双指缩放，均允许和页面滚动同时识别
        let delegate = Health3DGestureDelegate()
        gestureDelegate = delegate

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.delegate = delegate
        pan.maximumNumberOfTouches = 1
        arView.addGestureRecognizer(pan)

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        pinch.delegate = delegate
        arView.addGestureRecognizer(pinch)

        if state == .ready { startUpdates() }
    }

    func detach() {
        guard didAttach else { return }
        updateToken?.cancel()
        updateToken = nil
        loadTask?.cancel()
        loadTask = nil
        loadGeneration += 1
        stageAnchor?.removeFromParent()
        stageAnchor = nil
        root = nil
        inner = nil
        gestureDelegate = nil
        isDragging = false
        didAttach = false
        didRequestLoad = false
        arView = nil
        state = .loading
    }

    // MARK: 模型异步加载 + 归一化

    func retry() {
        guard loadTask == nil else { return }
        didRequestLoad = false
        loadIfNeeded()
    }

    func loadIfNeeded() {
        guard !didRequestLoad else { return }
        didRequestLoad = true

        guard let url = Bundle.main.url(forResource: Health3DModelInfo.resourceName,
                                        withExtension: Health3DModelInfo.resourceExtension) else {
            state = .failed("模型文件缺失：realistic-male-character.usdz 未打进 Bundle")
            updateToken?.cancel()
            updateToken = nil
            return
        }

        state = .loading
        updateToken?.cancel()
        updateToken = nil
        loadGeneration += 1
        let generation = loadGeneration
        loadTask = Task { [weak self] in
            do {
                try Task.checkCancellation()
                // iOS 17 真实 API：Entity(contentsOf:) 异步构造要 iOS 18；loadAsync(contentsOf:) 返回的
                // LoadRequest<Entity> 是 Combine Publisher，没有 .value。
                // 改用 iOS 13 起就有的同步 Entity.load(contentsOf:)（throws -> Entity），
                // 放到 detached 后台任务里解析，主线程不阻塞；回到当前 MainActor 任务再 install
                let model = try await Task.detached(priority: .userInitiated) {
                    try Entity.load(contentsOf: url)
                }.value
                guard let self, self.loadGeneration == generation else { return }
                self.install(model: model)
            } catch {
                guard let self, self.loadGeneration == generation else { return }
                self.state = .failed("模型加载失败：\(error.localizedDescription)")
                self.updateToken?.cancel()
                self.updateToken = nil
            }
            guard let self else { return }
            if self.loadGeneration == generation { self.loadTask = nil }
        }
    }

    private func install(model: Entity) {
        guard let innerEntity = inner else {
            state = .failed("场景尚未就绪")
            return
        }

        let before = model.visualBounds(relativeTo: nil)
        let height = before.extents.y
        guard height.isFinite, height > 0.05 else {
            state = .failed("模型包围盒异常，无法归一化")
            return
        }

        // 归一化：等比缩到 1.55m 高，脚底落在 y=0，水平居中
        let ratio = Health3DModelInfo.normalizedHeight / height
        model.scale = model.scale * ratio

        // 未挂载实体的 visualBounds 不保证反映自身 scale：直接用首次包围盒 × ratio 换算到父空间
        model.position = model.position + SIMD3<Float>(-before.center.x * ratio,
                                                       -before.min.y * ratio,
                                                       -before.center.z * ratio)
        model.name = "realistic-male-character"

        // 幂等：先清掉 inner 里已装的旧模型，避免叠两个
        for child in innerEntity.children { child.removeFromParent() }
        innerEntity.addChild(model)
        innerEntity.scale = SIMD3<Float>(widthScale, 1, 1)
        state = .ready
        if isActive { startUpdates() }
    }

    // MARK: 每帧更新（SceneEvents.Update，跟 ProMotion 120Hz 同步，不用 Timer 跳帧）

    private func startUpdates() {
        guard updateToken == nil, let scene = arView?.scene else { return }
        updateToken = scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            MainActor.assumeIsolated {
                self?.tick(deltaTime: event.deltaTime)
            }
        }
    }

    private func tick(deltaTime: TimeInterval) {
        // 模型没就绪（加载中 / 失败）时不要再以 120Hz 空转底座，省掉无意义的每帧提交
        guard isActive, autoRotate, !isDragging, state == .ready, let rootEntity = root else { return }
        let dt = Float(min(max(deltaTime, 0), 0.1))
        guard dt > 0 else { return }
        yaw = (yaw + Health3DModelInfo.autoSpinSpeed * dt)
            .truncatingRemainder(dividingBy: .pi * 2)
        rootEntity.orientation = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))
    }

    // MARK: 手势

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        switch recognizer.state {
        case .began:
            isDragging = true
        case .changed:
            let dx = recognizer.translation(in: recognizer.view).x
            recognizer.setTranslation(.zero, in: recognizer.view)
            yaw = (yaw + Float(dx) * 0.011).truncatingRemainder(dividingBy: .pi * 2)
            root?.orientation = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))
        case .ended, .cancelled, .failed:
            isDragging = false
        default:
            break
        }
    }

    @objc private func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
        guard recognizer.state == .changed else { return }
        let next = zoom * Float(recognizer.scale)
        // 缩放以脚底（stage 原点）为锚点：1.5 倍时头顶到 y≈1.55m，超出 60° 视场（可见半高≈1.25m）被裁。
        // 上限收到 1.2：头顶 y = 1.55 × (zoom / 1.5)，需 zoom ≤ 1.25 × 1.5 / 1.55 ≈ 1.21 才不出画，取 1.2 留余量；若要保留 1.5 倍，改为以人物中点为锚点：
        // root?.position = SIMD3<Float>(0, Health3DModelInfo.normalizedHeight * 0.5 * (1 - zoom), 0)（applyTransforms / resetView 中同样要归零）
        zoom = min(max(next, 0.7), 1.2)
        recognizer.scale = 1
        root?.scale = SIMD3<Float>(repeating: zoom)
    }

    // MARK: 外部驱动（都不发布 @Published，避免面板整体刷新）

    func setWidthScale(_ scale: Float) {
        let clamped = min(max(scale, 0.90), 1.08)
        guard abs(clamped - widthScale) > 0.0005 else { return }
        widthScale = clamped
        inner?.scale = SIMD3<Float>(clamped, 1, 1)
    }

    func setActive(_ active: Bool) {
        guard isActive != active else { return }
        isActive = active
        if active {
            root?.isEnabled = true
            if state == .ready { startUpdates() }
        } else {
            // 离屏 / 切后台：停订阅 + 停内容渲染
            updateToken?.cancel()
            updateToken = nil
            root?.isEnabled = false
        }
    }

    func resetView() {
        yaw = 0
        zoom = 1
        applyTransforms()
    }

    private func applyTransforms() {
        root?.orientation = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))
        root?.scale = SIMD3<Float>(repeating: zoom)
        inner?.scale = SIMD3<Float>(widthScale, 1, 1)
    }
}

// MARK: - ARView 包装（RealityKit 原生，非 AR）

struct Health3DSceneView: UIViewRepresentable {
    let controller: Health3DSceneController
    let background: UIColor
    let widthScale: Float
    let autoRotate: Bool
    let isActive: Bool

    final class Coordinator {
        var lastBackground: UIColor?
        weak var controller: Health3DSceneController?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> ARView {
        let arView = ARView(frame: .zero,
                            cameraMode: .nonAR,
                            automaticallyConfigureSession: false)
        // 画质：renderOptions 里只有 .disable* 降质开关，默认就是最高画质，故不插入任何选项
        arView.renderOptions = []
        arView.environment.background = .color(background)
        arView.environment.lighting.intensityExponent = 1.0
        // 背景由 environment.background 画成不透明纯色，声明不透明可让 CoreAnimation 跳过整层混合
        arView.isOpaque = true
        arView.backgroundColor = .clear

        context.coordinator.lastBackground = background
        context.coordinator.controller = controller

        controller.attach(arView)
        controller.autoRotate = autoRotate
        controller.setActive(isActive)
        controller.setWidthScale(widthScale)
        controller.loadIfNeeded()
        return arView
    }

    func updateUIView(_ arView: ARView, context: Context) {
        if context.coordinator.lastBackground != background {
            context.coordinator.lastBackground = background
            arView.environment.background = .color(background)
        }
        controller.autoRotate = autoRotate
        controller.setActive(isActive)
        controller.setWidthScale(widthScale)
    }

    static func dismantleUIView(_ uiView: ARView, coordinator: Coordinator) {
        coordinator.controller?.detach()
    }
}

// MARK: - 健康栏 3D 面板

struct Health3DView: View {
    /// 最近一次体重（kg），没有记录传 nil
    let latestKg: Double?
    /// 增肌目标体重（kg），默认 70
    let targetKg: Double
    /// 距目标还差多少（kg），已达标时 <= 0
    let delta: Double?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var controller = Health3DSceneController()
    @State private var autoRotateUser: Bool?
    @State private var isVisible = false

    /// 默认自动慢转，但「减少动态效果」开启时默认不转；用户手动切换后以用户选择为准
    private var autoRotate: Bool { autoRotateUser ?? !reduceMotion }

    var body: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "体型示意",
                              trailing: "仅视觉示意",
                              symbol: "figure.stand")
                stageArea
                statsRow
                Text("横向宽度随体重相对目标变化（0.90–1.08 倍），仅视觉示意，非医学 / 体成分模型。")
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onDisappear { isVisible = false }
        .onChange(of: controller.state) { _, newState in
            if case .failed(let message) = newState {
                AccessibilityNotification.Announcement(message).post()
            }
        }
    }

    // MARK: 3D 区域

    private var stageArea: some View {
        ZStack(alignment: .bottomTrailing) {
            Health3DSceneView(controller: controller,
                              background: sceneBackground,
                              widthScale: widthScale,
                              autoRotate: autoRotate,
                              isActive: isVisible && scenePhase == .active)
                .frame(height: 216)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibilityText)

            controls
        }
        .frame(height: 216)
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear {
                        updateVisibility(geo.frame(in: .global))
                    }
                    .onChange(of: geo.frame(in: .global)) { _, frame in
                        updateVisibility(frame)
                    }
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Palette.stroke.opacity(0.55), lineWidth: 1)
        )
        .overlay(alignment: .center) { statusOverlay }
    }

    private func updateVisibility(_ frame: CGRect) {
        // 非懒加载 ScrollView 里 onDisappear 不会因滚出屏幕触发，必须按可见性停渲染
        let screen = UIScreen.main.bounds
        isVisible = frame.maxY > screen.minY && frame.minY < screen.maxY
    }

    private var controls: some View {
        HStack(spacing: 6) {
            Button {
                autoRotateUser = !autoRotate
            } label: {
                Image(systemName: autoRotate ? "pause.fill" : "play.fill")
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
            .accessibilityLabel(autoRotate ? "暂停自动慢转" : "开始自动慢转")

            Button {
                controller.resetView()
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
            .accessibilityLabel("复位视角")
        }
        .padding(8)
    }

    @ViewBuilder
    private var statusOverlay: some View {
        switch controller.state {
        case .ready:
            EmptyView()
        case .loading:
            VStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("模型加载中…")
                    .font(Typo.ui(11))
                    .foregroundStyle(Palette.dim)
            }
            .padding(10)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        case .failed(let message):
            VStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(Palette.amber)
                Text(message)
                    .font(Typo.ui(11))
                    .foregroundStyle(Palette.dim)
                    .multilineTextAlignment(.center)
                Button("重试") { controller.retry() }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .padding(12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(.horizontal, 12)
        }
    }

    // MARK: 体重数据行

    private var statsRow: some View {
        HStack(spacing: 10) {
            statCell(title: "最近体重",
                     value: latestKg.flatMap { $0.isFinite && $0 > 0 ? String(format: "%.1f kg", $0) : "数据异常" } ?? "暂无")
            Divider().frame(height: 26)
            statCell(title: "目标", value: targetKg.isFinite && targetKg > 0 ? String(format: "%.0f kg", targetKg) : "—")
            Divider().frame(height: 26)
            statCell(title: "还差", value: deltaText)
        }
    }

    private func statCell(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(Typo.ui(10.5))
                .foregroundStyle(Palette.dim)
            Text(value)
                .font(Typo.mono(13, .semibold))
                .foregroundStyle(Palette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var deltaText: String {
        guard let kg = latestKg, kg.isFinite, kg > 0 else { return "—" }
        // 服务器 delta_to_target 缺失时用 target - latest 本地兜底，与体重面板口径一致
        let fallback: Double? = targetKg.isFinite && targetKg > 0 ? targetKg - kg : nil
        guard let d = delta ?? fallback, d.isFinite else { return "—" }
        return d <= 0 ? "已达体重目标" : String(format: "%.1f kg", d)
    }

    // MARK: 派生值

    /// 体重联动：每偏离目标 1% 体重 → 宽度变化 0.9%，clamp 0.90...1.08；无数据 = 1.0
    private var widthScale: Float {
        guard let kg = latestKg, kg.isFinite, kg > 0, targetKg.isFinite, targetKg > 0 else { return 1.0 }
        let rel = (kg - targetKg) / targetKg
        let raw = 1.0 + rel * 0.9
        return Float(min(1.08, max(0.90, raw)))
    }

    private var sceneBackground: UIColor {
        let style: UIUserInterfaceStyle = colorScheme == .dark ? .dark : .light
        let base = UIColor(Palette.bgRaised)
        return base.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
    }

    private var accessibilityText: String {
        var parts: [String] = ["3D 人物示意"]
        if let kg = latestKg {
            if kg.isFinite && kg > 0 {
                parts.append(String(format: "最近体重 %.1f 公斤", kg))
            } else {
                parts.append("最近体重数据异常")
            }
        } else {
            parts.append("暂无体重记录")
        }
        if targetKg.isFinite && targetKg > 0 {
            parts.append(String(format: "目标 %.0f 公斤", targetKg))
        } else {
            parts.append("目标未设置")
        }
        let resolvedDelta: Double? = latestKg.flatMap { kg -> Double? in
            guard kg.isFinite, kg > 0 else { return nil }
            if let d = delta { return d }
            return targetKg.isFinite && targetKg > 0 ? targetKg - kg : nil
        }
        if let d = resolvedDelta, d.isFinite {
            parts.append(d <= 0 ? "已达标" : String(format: "还差 %.1f 公斤", d))
        }
        parts.append("宽度缩放仅为视觉示意，可用右下角按钮暂停自动旋转或复位视角")
        return parts.joined(separator: "，")
    }
}
