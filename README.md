<!-- 改动记录：2026-12-18 新建中文说明（GitHub/Actions/Xcode Cloud/TestFlight 全流程） -->
# 消消乐（tvOS）

SwiftUI 写的 Apple TV 三消小游戏：8×8 棋盘，交换相邻棋子凑三连消除，
下落补充、连锁倍率计分、每局 30 步。适配 Apple TV 遥控器焦点引擎：
方向键移动光标，Select 选中/交换。

- 最低系统：tvOS 17
- 工程生成：XcodeGen（`project.yml`），不直接提交 `.xcodeproj`
- 本地不需要 Mac 即可用 GitHub Actions 做未签名编译验证

## 玩法

1. 方向键（或触控板滑动）移动光标到一颗棋子，按 Select 选中（白框变粗）。
2. 再移动到相邻棋子按 Select 交换；换完凑不出三连会自动换回，不扣步数。
3. 三颗以上同色横/竖相连即消除，上方棋子下落、顶部随机补新；
   连锁消除有倍率加分（第 2 连 x2、第 3 连 x3……）。
4. 30 步用完结算得分，选「再来一局」重开。无路可走时棋盘自动重洗，不扣步数。

## 目录结构

```
tvos-match3/
├── project.yml                  # XcodeGen 工程描述
├── .github/workflows/build.yml  # GitHub Actions 未签名编译
└── Match3/
    ├── App/Match3App.swift          # App 入口
    ├── Models/Tile.swift            # 棋子模型
    ├── ViewModels/GameViewModel.swift  # 游戏逻辑
    └── Views/
        ├── ContentView.swift        # 棋盘 + 计分侧栏
        └── TileView.swift           # 单颗棋子
```

## 一、推到 GitHub 并用 Actions 编译验证（免 Mac、免证书）

1. 在 GitHub 新建仓库（公开仓库 Actions macOS 构建机免费不限量；
   私有仓库每月有免费额度，约够 193 分钟 macOS 构建）。
2. 本地推送：

   ```bash
   cd tvos-match3
   git init
   git add .
   git commit -m "tvOS 消消乐骨架"
   git branch -M main
   git remote add origin https://github.com/<你的用户名>/<仓库名>.git
   git push -u origin main
   ```

3. 打开仓库的 **Actions** 页，`Build tvOS` 工作流会自动运行：
   它在 macOS runner 上装 XcodeGen、生成 `Match3.xcodeproj`，
   再用 `xcodebuild -sdk appletvsimulator CODE_SIGNING_ALLOWED=NO` 做未签名编译。
4. 绿勾 = 代码能编译。注意：未签名模拟器包**不能**装到真 Apple TV，
   这一步只验证代码无误。

## 二、用 Xcode Cloud 编译（需开发者账号）

Xcode Cloud 是苹果的云端 CI，开发者计划每月含 25 计算小时。
它需要先在 Xcode 里把工程与 App Store Connect 关联，**首次配置需要一台能跑
新版 Xcode 的 Mac**（或借用/租用云 Mac 完成一次性配置）：

1. 在 Mac 上装 XcodeGen（`brew install xcodegen`），在项目目录跑 `xcodegen generate`。
2. 用 Xcode 打开 `Match3.xcodeproj`，把 Bundle ID 改成你自己的
   （`project.yml` 里 `PRODUCT_BUNDLE_IDENTIFIER`，默认 `com.example.match3`），
   Signing & Capabilities 里选你的开发者 Team。
3. 菜单 Product → Xcode Cloud → Create Workflow，按向导关联 App Store Connect
   里的 App 记录，选 tvOS 平台、Archive 动作和 TestFlight 分发。
4. 之后每次推代码，Xcode Cloud 自动编译、签名并上传 TestFlight，不再需要 Mac。

## 三、签名与 TestFlight 装到 Apple TV（需你的开发者证书）

真机安装必须签名，这一步无法用未签名构建代替，需要你自己的
Apple Developer 账号（已有）完成：

1. **改 Bundle ID**：`project.yml` 中 `PRODUCT_BUNDLE_IDENTIFIER`
   改为你名下的唯一 ID（如 `com.<你的标识>.match3`），重新 `xcodegen generate`。
2. **建 App 记录**：App Store Connect → 我的 App → 新建 App，
   平台选 tvOS，Bundle ID 选上一步那个。
3. **签名归档**（二选一）：
   - Xcode Cloud：按上面第二节配好 Workflow，触发 Archive + TestFlight 分发，
     苹果云端用你的证书自动签名；
   - 本地/云 Mac：Xcode 里选 Any Apple TV (arm64) → Product → Archive →
     Distribute App → App Store Connect 上传。
   - GitHub Actions 也能做签名构建，但要把证书与描述文件以 Secrets 形式
     注入 runner，配置较繁琐，骨架里未包含，需要时再加。
4. **TestFlight 安装**：构建处理完成后，在 App Store Connect 的 TestFlight 页
   把自己加为内部测试员；在 Apple TV 上装 TestFlight App，
   用同一 Apple ID 登录，即可下载安装本游戏。内部测试构建有效期 90 天，
   过期重新上传一版即可。

## 四、本地开发（有 Mac 时）

```bash
brew install xcodegen
xcodegen generate
open Match3.xcodeproj
```

在 Xcode 里选 Apple TV 模拟器运行即可；遥控器方向键/Select
在模拟器里对应键盘方向键与回车。

## 后续可加

- App 图标（tvOS 需 Brand Assets 分层图）与启动图
- 音效、粒子消除动画、关卡目标（限时模式）
- 最高分存档（UserDefaults / iCloud）
