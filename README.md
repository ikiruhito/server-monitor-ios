# NekoMoni · iOS 原生监控客户端（v2.2）

配合 `~/server-monitor`（Python 后端）的 iOS 客户端。**Swift + SwiftUI 原生实现**，
没有 WebView、没有 Flutter/RN、没有网页套壳。

- Bundle ID：`fun.purefeed.monitor`
- 显示名：`NekoMoni`
- 最低系统：**iOS 17.0**
- 版本：**5.0（build 1）**，`MARKETING_VERSION=5.0`、`CURRENT_PROJECT_VERSION=1`（NekoMoni 版本线；v4.4 为 LifeOS 原生动效升级）
- 五栏：总览 / 日志 / API / 团队 / 设置
- 写操作统一走 `POST /api/v1/ops/prepare` → Face ID → `POST /api/v1/ops/execute`（一次性 nonce + 确认词），不降级
- v2.2 第一批：信息减法、团队两列卡片、连续工作时长、一句话想法、额度估算/未知口径
- v2.2 第二批：合作图、服务注册表动态渲染、接口/Bark/定时任务、Key 管理、24h 四指标、服务器重启、团队直聊、最高优先级

### v2.2 第二批边界

- 合作图只画后端任务账本里的真实关系；休息成员灰显且不连线；最高优先级运行时追加模型额度节点。
- 服务列表完全由 `/api/v1/services` 驱动；核心服务与未登记单元按后端策略只读，危险服务额外警告。
- Key 管理只管理 NekoMoni 客户端 Token；外部服务 Key 只读。列表只显示后端掩码尾号。
- 24h 曲线使用批量 `/history?range=24h&metrics=cpu,mem,disk,swap`，空桶保持缺口，不插值。
- 所有新增字段可选解码；缺失显示“未知/未下发”，不补 0。写操作仍受后端 token scope 与 Tailscale 网络范围约束。

---

## 目录结构

```
monitor-ios/
├── Monitor.xcodeproj/
│   ├── project.pbxproj                     # 手写，由 tools/gen_pbxproj.py 生成
│   └── xcshareddata/xcschemes/Monitor.xcscheme
├── Monitor/
│   ├── App/MonitorApp.swift                # @main、五栏 TabView、前后台刷新
│   ├── Design/
│   │   ├── Theme.swift                     # 深色 geek 调色板、等宽字体、状态语义
│   │   └── Glass.swift                     # Liquid Glass 封装（iOS 26+）/ 材质降级
│   ├── Models/Models.swift                 # 全部 API 模型 + 容错解码
│   ├── Models/V22Models.swift              # v2.2 写回执/注册表/Key/最高优先级/合作图/24h
│   ├── Networking/
│   │   ├── APIClient.swift                 # URLSession、错误模型、TLS 1.2+、地址规范化
│   │   ├── BiometricAuth.swift             # Face ID 闸门（不降级）
│   │   └── Keychain.swift                  # token 唯一存储位置
│   ├── Store/AppStore.swift                # 单例状态、并发刷新、未读计数
│   ├── Store/AppStoreV22.swift             # 写网关/Key/直聊/最高优先级动作
│   ├── Support/
│   │   ├── Formatters.swift                # 百分比/字节/速率/时长格式化
│   │   └── NotificationManager.swift       # 本地通知 + 后台刷新
│   ├── Views/                              # 五栏 + 复用组件
│   ├── Assets.xcassets/                    # AppIcon、AccentColor、LaunchBackground
│   └── Info.plist
├── tools/
│   ├── gen_pbxproj.py                      # 重新生成工程文件（新增源文件后跑一次）
│   ├── validate_project.py                 # 工程引用完整性自检
│   ├── DecodeSelfTest.swift                # 解码/格式化/错误文案测试
│   ├── LiveClientTest.swift                # 对真实后端的联调测试
│   └── run_selftest.sh                     # 一键自检
└── .github/workflows/ios-build.yml         # macos-latest 无签名构建 + Monitor.ipa
```

---

## 构建

### 本地（需要 Xcode 15+）

```bash
open Monitor.xcodeproj
# 选中 Monitor scheme，选真机或模拟器，Run
```

命令行构建模拟器版本（不需要签名）：

```bash
xcodebuild -project Monitor.xcodeproj -scheme Monitor \
  -sdk iphonesimulator -configuration Debug \
  CODE_SIGNING_ALLOWED=NO build
```

真机无签名构建（CI 同款）：

```bash
xcodebuild -project Monitor.xcodeproj -scheme Monitor \
  -sdk iphoneos -configuration Release \
  -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" DEVELOPMENT_TEAM="" build
```

### GitHub Actions

`.github/workflows/ios-build.yml`：

- 触发：`workflow_dispatch`（手动）+ push 到 `main`/`master`（仅当 `Monitor/**`、
  `Monitor.xcodeproj/**` 或 workflow 自身变化）
- Runner：`macos-latest`
- 构建：`xcodebuild -sdk iphoneos CODE_SIGNING_ALLOWED=NO`
- 打包：把 `Monitor.app` 放进 `Payload/`，zip 成 **未签名 `Monitor.ipa`**
- 产物：`actions/upload-artifact`，artifact 名 `Monitor-ipa-<run_number>`，保留 30 天
- 另外上传 `build-logs-<run_number>`（构建日志，失败时排查用）

构建产物下载后是 `Monitor.ipa`，**未签名**，需要自己签名才能装到真机。

---

## 安装（自签名）

CI 产物是未签名 ipa。以下三种方式任选：

### 方式 A：Xcode 直接装（最简单）

1. `open Monitor.xcodeproj`
2. 选中 target → Signing & Capabilities → Team 选自己的开发者账号
3. Bundle Identifier 改成自己的（如 `fun.purefeed.monitor.dev`，避免冲突）
4. 连真机，Run

### 方式 B：用 `codesign` + `ideviceinstaller` 手动签 ipa

```bash
# 1. 解包
unzip Monitor.ipa -d out

# 2. 准备一个描述文件（从 Apple Developer 下载，或用 Xcode 生成后取出）
#    ~/Library/MobileDevice/Provisioning Profiles/xxx.mobileprovision

# 3. 把描述文件塞进 app
cp xxx.mobileprovision out/Payload/Monitor.app/embedded.mobileprovision

# 4. 用描述文件里的 entitlements 重签
codesign -f -s "Apple Development: you@example.com (TEAMID)" \
  --entitlements entitlements.plist \
  out/Payload/Monitor.app

# 5. 重新打包
cd out && zip -qry ../Monitor-signed.ipa Payload && cd ..

# 6. 装到设备（需 libimobiledevice）
ideviceinstaller -i Monitor-signed.ipa
```

> entitlements 至少要包含 `application-identifier`、`keychain-access-groups`
> （Keychain 存 token 需要），以及 `com.apple.developer.team-identifier`。
> 直接从 Xcode 导出一个已签名的 ipa 并复制它的 entitlements 最省事：
> `codesign -d --entitlements :- Monitor.app`

### 方式 C：AltStore / Sideloadly / TrollStore 等工具

把 `Monitor.ipa` 丢进去，用 Apple ID 签名安装即可（免费账号 7 天有效期）。

---

## 首次配置

1. 手机连上 Tailscale（服务器入口只在 tailnet 内可达）
2. 打开 Monitor → **设置**
3. 服务器地址默认已是 `https://deeptutor-server.tail5a78ba.ts.net:8443`，
   不对就改
4. 粘贴 **ios 客户端 token**（在服务器 `~/server-monitor/tokens.json` 的
   `tokens.ios.token`；没有就加一条，然后重启不需要，后端按 mtime 热加载）
5. 点「保存并校验」——会先打免鉴权的 `/api/v1/health` 确认连得上，
   再带 token 打 `/api/v1/summary` 确认权限，通过才落盘

校验失败会直接告诉你卡在哪一步：

| 现象 | 含义 |
| --- | --- |
| 无法连接服务器 | 手机没连 Tailscale，或服务器/端口不对 |
| Token 无效或已轮换（401） | token 不对，或后端 tokens.json 已换 |
| TLS 连接失败 | 证书/域名问题，仅支持 TLS 1.2+ |
| 服务器内部错误（5xx） | 后端异常，看 `journalctl -u server-monitor` |

---

## 安全设计（对应 I12 / I13）

| 要求 | 实现 |
| --- | --- |
| token 只存 Keychain | `Keychain.swift`，`kSecClassGenericPassword` + `WhenUnlockedThisDeviceOnly` |
| 禁止 UserDefaults 存 token | 全工程无 `UserDefaults` 调用（服务器地址、已读位置也在 Keychain） |
| 仅 TLS 1.2+ | Info.plist `NSAllowsArbitraryLoads=false` + `URLSessionConfiguration.tlsMinimumSupportedProtocolVersion = .TLSv12` |
| Key 默认打码 | API 栏渠道卡固定显示 `••••••••`，并标注「不可查看」；后端一期也不返回密钥 |
| 查看全文二次确认 | 一期不提供（后端不返回密钥）；文案已说明二期规则 |
| 剪贴板 15s 清空 | 一期无复制入口；二期随写操作一起实现 |
| 只读 | `APIClient` 只实现 GET，无任何 POST/PUT/DELETE |
| 写操作二期 | API 栏「Key 管理」按钮禁用 + `PhaseTwoNotice` 说明准入条件 |
| 错误脱敏 | 错误文案不含 URL 路径、header、token（自检里有断言） |

---

## 自检

本机没有 Xcode 也能跑：

```bash
./tools/run_selftest.sh
```

做三件事：

1. **工程结构校验**（`validate_project.py`）：解析手写的 `project.pbxproj`，
   确认每个对象引用都有定义、没有孤儿对象、工程引用的文件都在磁盘上、
   Sources/Resources 阶段覆盖全部源文件、关键 build settings 正确
2. **语法解析**：对 `Monitor/**/*.swift` 逐个 `swiftc -parse`
3. **解码与纯函数测试**（169 项）：用 `tools/fixtures/*.json`（真实后端响应）
   验证每个模型都能解出来；再喂退化响应（`null` / `"unknown"` / 字段缺失 /
   未知新字段）确认不会炸整页；覆盖公司页五类场景（活跃/完成/stale/缺 ccam/清理补录）、
   日志去重与来源、版本检查（有新版本/无 IPA）；最后测地址规范化、格式化、错误文案脱敏
4. **真实后端联调**（52 项，后端可达时自动跑）：8 个端点 + 来源筛选 +
   401 / 断网 / 非法地址三条错误路径

联调（需要后端在跑）：

```bash
swiftc -swift-version 5 Monitor/Models/Models.swift Monitor/Networking/APIClient.swift \
       Monitor/Support/Formatters.swift tools/LiveClientTest.swift -o /tmp/live
/tmp/live http://127.0.0.1:8420 ~/server-monitor/tokens.json
```

会打全部只读接口 + 401 / 断网 / 非法地址三条错误路径。

---

## 加源文件之后

`project.pbxproj` 是脚本生成的，别手改。新增 `.swift` 后：

```bash
# 编辑 tools/gen_pbxproj.py 的 SOURCES 和 GROUPS
python3 tools/gen_pbxproj.py
python3 - <<'EOF'
# 同步 scheme 里的 target id（gen 脚本每次都会重算 id）
import re
src = open('Monitor.xcodeproj/project.pbxproj').read()
tid = re.search(r'\t\t([0-9A-F]{24}) /\* Monitor \*/ = \{\n\t\t\tisa = PBXNativeTarget;', src).group(1)
p = 'Monitor.xcodeproj/xcshareddata/xcschemes/Monitor.xcscheme'
s = open(p).read()
s = re.sub(r'BlueprintIdentifier = "[0-9A-F]{24}"', 'BlueprintIdentifier = "%s"' % tid, s)
open(p, 'w').write(s)
EOF
python3 tools/validate_project.py
```

> 对象 ID 是路径的 sha1 前 22 位，内容不变则 ID 不变，diff 很小。

---

## 与后端 API 的对应

统一前缀 `/api/v1`，字段 `snake_case`，时间一律 Unix 秒（UTC）。

| 端点 | 用在 |
| --- | --- |
| `/health`（免鉴权） | 设置页连通性校验第一步 |
| `/summary` | 总览（状态灯、DeepTutor、体征、服务、额度摘要）、日志页活动告警 |
| `/history?metric=&range=` | 总览曲线（cpu/mem/swap/disk/net × 1h/6h/24h/7d） |
| `/services` | 总览服务列表（含探活详情） |
| `/logs?limit=` | 日志时间线（告警 + 事件合并，触发/恢复成对展示） |
| `/llm` | API 栏今日额度 |
| `/api-providers` | API 栏平台卡 + 渠道卡 |
| `/company` | 公司栏：员工状态/产出/一句话想法/清理事件 + 新鲜度 |
| `/version?current=` | 设置页「关于」的版本检查与 IPA 下载 |
| `/downloads/<file>.ipa` | IPA 下载（`Link` 直接打开，走同一条 tailnet 入口） |

`/alerts`、`/processes`、`POST /alerts/test` 一期 app 未接入（面板够用，
写操作与测试推送留二期）。

### 版本检查（v1.1）

- 当前版本从 `Bundle.main` 读（`AppVersion.marketing`），**不再硬编码**。
- 进设置页自动检查一次，可手动「检查更新」。
- 后端返回 `update_available=true` 时显示红点 + 版本号 + 更新说明 + 下载按钮；
  否则显示「已是最新版本」。
- IPA 未上传时按钮不出现，改为提示「IPA 暂不可下载」，不假装可点。

---

## 设计说明

- **Liquid Glass**：`GlassSurface` 用 `#if compiler(>=6.2)` + `#available(iOS 26.0)`
  判断。有 iOS 26 SDK 时走系统 `glassEffect`；老 SDK 或老系统退化为
  `ultraThinMaterial` + 渐变描边 + 阴影。用 `compiler` 判断而不是只看
  `#available`，是为了让没有 iOS 26 SDK 的 Xcode 也能编过。
- **深色 geek 风**：`UIUserInterfaceStyle=Dark` + `preferredColorScheme(.dark)`，
  背景 `#07090C`，等宽数字 `design: .monospaced`。
- **状态语义**：`StatusPalette` 统一把 `green/yellow/red/ok/degraded/down/unknown`
  映射成颜色、图标、中文标签，避免各页面各写一套。
- **容错解码**：`Flex` 类型接受数字/字符串/bool/null，后端用 `"unknown"` 表示
  「读不到」时 UI 显示 `—` 而不是 `0` 或 `false`。任何字段类型不符都只影响该字段。
- **错误可读**：`APIError` 每个 case 都有 `message` + `hint` + `symbol`，
  断网/超时/401/403/404/429/5xx/TLS/解码失败各有对应文案。
- **未读红点**：`lastReadLogTs` 存 Keychain，`TabView.badge` 显示晚于该时间的条数。

---

## 已知限制

- 本机是 Linux，没有 Xcode，**没有实跑过 `xcodebuild`**；CI workflow 已加版本断言
  （`CFBundleShortVersionString=1.1.0`、`CFBundleVersion=2`、Bundle ID、显示名），
  构建失败会直接 fail。真机编译需在 Mac 或 CI 上确认一次。
- 一期**只读**，不能新增/轮换 Key、不能启停渠道
- 本地通知依赖 app 刷新（30s 定时或前台），不做远程推送（后端用 Bark）
- 后台刷新由系统调度（`BGAppRefreshTask`，最早 15 分钟），不保证准点
- 曲线粒度跟随后端分桶（≤500 点/次）
- CI 只做无签名构建，不产出可直接安装的签名 ipa

---

## 二期待办

- Key 管理写接口：私有网络限制、独立管理 token、二次确认、15 分钟会话、全量审计
- Key 明文查看：二次确认 + 30s 自动回打码 + 切后台立即打码 + 复制后 15s 清空剪贴板
- 接入 `/alerts`（完整告警历史 + 状态机）与 `POST /alerts/test`（测试推送）
- 接入 `/processes`（Top 内存/CPU 进程）
