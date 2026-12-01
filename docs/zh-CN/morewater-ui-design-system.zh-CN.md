# morewater「深渊静谧 / Abyss Still」UI 设计系统

> 版本：**v1.0.1**（冻结 tag `freeze/morewater-v1.0.1-20260623`，HEAD `de6650f`，分支 `codex/smart-proxy-home-20260613-174714`）。设计锚点源码取自 v1.0 冻结点（HEAD `84f5efb`，tag `freeze/morewater-ui-v1.0-20260622`）；v1.0.1 的 Hero 横向流动水线增量（`e2c4c25` 已合入 `de6650f`）见正文 §3.2 / §3.4 的 v1.0.1 注记。
> 适用范围：mclash 新手首页（`lib/custom/beginner_home.dart`），未改基座 Dashboard/Proxies/Profiles/Tools。
> 目的：让接手者据此**复刻 / 维护 / 扩展**这套设计，而不必反推 6000 行自绘代码。
> 所有色值、字段、行号均取自冻结 HEAD 源码实测，不是凭空设定。

---

## 0. 一句话

morewater 的视觉内核是「水」。整个首页是一片**沉浸式深海水体**：你的网络就是水，开模式 = 让水开始流动，开场景 = 给某条水流单独引一条管道。所有状态（连接 / 模式 / 场景）都用「水位、液面、注水、光」表达，而不是用进度条、徽章、emoji。

---

## 1. 品牌内核

- **品牌名**：Mclash（出品 morewater）。首页左上品牌头 `_MclashBrandHeader`（`beginner_home.dart:2503`）显示主字 `Mclash` + 副字 `morewater waterline`（`:2516` / `:2527`）。
- **核心隐喻**：水（waterline = 水线 / 液面）。网络流动 = 水流动；停 = 静水；深度代理 = 水更深、白光液面浮现。
- **气质**：深、静、克制。深海是底色，光是稀缺的、点睛的；不喧哗、不堆术语、不用 emoji 当图标（emoji 仅保留在 `LaneSceneInfo.emoji` 数据字段里供别处兜底，UI 全用自绘 glyph）。

---

## 2. 色板（Color Tokens）

色板集中定义在 `_MclashTheme`（`beginner_home.dart:3517`，`of(context)` 在 `:3549`）。深色 = 主场景「深渊静谧」，浅色为兼容保留。**以深色为设计基准。**

### 2.1 深海三层（背景纵深）

| Token | 深色值 | 含义 |
|---|---|---|
| `background` | `#040A0F` | 深渊蓝黑——最底层 |
| `backgroundAlt` | `#081820` | 深海青——中层 |
| （顶层）| 顶部一缕极淡 glow | surface 顶 → 底垂直三层渐变，顶透一缕辉光 |

`_MclashHomeSurface`（`:2434`）用这三色做**顶亮 → 底暗的垂直渐变**，营造"越往下越深"的下潜感。

### 2.2 玻璃面板三级（卡片）

| Token | 深色值（均叠 80% 不透明）| 用途 |
|---|---|---|
| `panel` | `#0B1C24` @80% | 冷青墨玻璃——默认卡 |
| `panelDeep` | `#07151C` @80% | 更深一度——越往下潜的卡（网速 / 流量） |
| `panelActive` | `#0E2A33` @80% | 激活态卡 |

**设计意图**：卡片不是中性灰，而是"比海水深一度的冷青墨玻璃"。越靠页面下方的卡用 `panelDeep`，强化下潜。

### 2.3 暖白 ink（文字）

| Token | 深色值 | 用途 |
|---|---|---|
| `ink` | `#F3F1EA` | 主文字——**暖白**而非纯白，在冷海里更舒适 |
| `soft` | `#C9C2B5` | 次级文字 |
| `muted` | `#7E8C88` | 弱化 / 占位文字 |
| `line` | `#9FE8FF` @12% | 描边——**冷青**而非中性白，是水的颜色 |

### 2.4 水色三签名 + 暖金（点睛）

| Token | 深色值 | 角色 |
|---|---|---|
| `glow` | `#65D7FF` | 青——主发光色（连接、激活、已连接态横向流动水线、横向漂移亮点；v1.0.1 前为白光液面 + 注入光柱）|
| `aqua` | `#A7ECDB` | 薄荷青——注水水面高光、网速液面 |
| `sand` | `#D0B98A` | 暖金——三个场景方块共享的一粒"签名"暖高光，是冷海里唯一的暖色，把三块连成一套 |

> 浅色主题对应值（兼容保留）：`background #F7F7F2` / `backgroundAlt #EFEFEB` / `ink #151713` / `soft #4E5B55` / `muted #748078` / `aqua #3BB8C8` / `sand #B99D62`，`glow` 跟随 `colorScheme.primary`。

---

## 3. Hero——沉浸式深海主视觉

Hero 是全屏视觉重心，组件 `_MclashConnectionHero`（`:2604`）/ 状态 `_MclashConnectionHeroState`（`:2612`）/ 外壳 `_MclashHeroShell`（`:2558`）/ 自绘 `_WaterlinePainter`（`:3102`）。

### 3.1 体积水体

- 水体高度 **134px**（冻结值，经 v2 的 168 → v8 的 142 → v9 的 134 逐步收紧，见 ROADMAP 紧凑化）。
- 液面以下整片**上亮（水面折射光）→ 下暗（深渊）**的垂直渐变，是"体积感"的来源。

### 3.2 发光液面 + 流动水线 gate（v1.0.1 改为已连接态浮现）

- 液面有 blur glow 打底 + 清晰多停点高光线 + 折射高光带 + 漂移水珠。
- **关键规则（v1.0.1 修正，commit `e2c4c25`，已合入主分支 HEAD `de6650f`）**：那条"发亮流动水线"的显示条件从 `isDeep` 改为 **`isStart`（已连接即显示）**。
  - **已连接态（daily + deep）** → 都显示横贯 Hero 的**青色发光横向流动水线**：随 `progress` 横向流动、微弯，**daily 平缓克制、deep 更亮**。
  - **未连接** → 水线淡出为**纯净深海**（体积水体 + 浮标，无水线）。
  - 机制：`_waterlinePresence`（`:2635`）0→1 在场度，目标 `_waterlineTarget` 改随 `isStart` 切换；每帧在 `_controller` 的 tick 里指数趋近（`diff * 0.06`，`:2676`），实现水线平滑淡入 / 淡出，**不新增 controller**。
  - `_WaterlinePainter` 的 `waterline` 字段把整组水线 alpha 乘以它，~0 时跳过绘制。
- **改动缘由**：v6 曾把发光水线 gate 成仅 deep 显示，导致用户连日常代理（已连接）看不到流动水线，与"你的网络正在流动"语义不符。v1.0.1 修正为已连接即显示。
- ✅ **已合入并冻结**：`e2c4c25` 已合入主分支 HEAD `de6650f`（merge commit），并随 v1.0.1 公证版打包。本节描述的即当前主分支态。

### 3.3 海底品牌浮标（场景联动）

海底浮起品牌字，**联动当前场景开关**（只读 lanes 状态，不参与业务）：

| 场景 | 浮起的字（`beginner_home.dart:3050`）|
|---|---|
| 开 AI | `GPT` / `Claude` / `Gemini` / `Grok` |
| 开流媒体 | `Netflix` / `YouTube` / `Disney+` |
| 国内直连 | 不浮字 |

- 浮标纯白、透明度 0.08~0.28 分层、低密度（每场景 3~4 个），上浮 + 左右晃动 + 水波折射扭曲 + 接近液面渐隐；关场景平滑淡出。
- 性能：浮标 `TextPainter` 按场景缓存于 `_floaterCache`（`:2638`），layout 一次复用，**绝不在 build/每帧重建**；构建逻辑 `_buildHeroFloaters`（`:3056`）。模型 `_HeroFloater`（`:3026`）。

### 3.4 横向漂移亮点（v1.0.1 删注入光柱后的替代）

> v1.0 曾在液面正下方画一道向下的 glow **注入光柱**（连接态 alpha ~0.26、宽度随呼吸微缩放）。
> **v1.0.1（commit `e2c4c25`，已合入主分支 HEAD `de6650f`）已彻底移除注入光柱**，回退上一版的"一撮 6 散点"`_paintFlowDots`，恢复对齐参考图的**单颗横向漂移亮点**：中间一颗 `aqua` 亮点随水线缓缓向右漂移、随水线淡入淡出。**单点而非散点 / 锥形光柱，更简洁、更省 CPU。**
> ✅ 同 §3.2：已合入并随 v1.0.1 公证版打包，本节即当前主分支态。

### 3.5 Hero ✕ 模式联动

读 `beginnerActiveModeProvider`：daily 海面平缓（波幅小、光柔，**v1.0.1 起已连接即显示流动水线**）；deep 更深邃（流动水线更亮 / 高光更明显 + 缓慢光呼吸）；null（未连接）淡出为纯净深海静止沉浸态。（v1.0.1 前：水线仅 deep 浮现、daily 无水线。）

---

## 4. 场景分流——深海玻璃方块

卡片 `_LaneSection`（`:1144`），三方块 `_LaneTile`（`:1241`）/ 状态 `_LaneTileState`（`:1250`）/ 绘制体 `_LaneTileBody`（`:1408`）/ 注水自绘 `_LaneFillPainter`（`:1638`）/ 状态文字 `_LaneStatusText`（`:1542`）/ 节点行 `_LaneNodeLine`（`:1812`）。布局为 `IntrinsicHeight + Row/Expanded` 三等宽（**有界约束，杜绝首页空白复发**，详见复盘文档）。

### 4.1 深海玻璃方块

- 未开块：`panel` @80% 玻璃 + 发丝描边（`ink` @12%），glyph 用冷白细线（`soft` @70%），上沿亮发丝 + 下沿微暗做玻璃厚度——**静水通透，不压暗别人**。

### 4.2 水位线状态语言（注水 / 静水）——核心创新

`_LaneFillPainter`（`:1638`）用"水位高度"表达开关，**不靠颜色单一维度**：

- **开启**：水位自下缓涨到约 30% 块高 + 水面 1px aqua@60% 高光 + 自下而上 glow 渐变（0.14→0）+ 局部向上微晕。
- **未开**：水位贴底，只剩一条静止暗水线（`ink` @16%）。
- 过渡由单短 `AnimationController`（`_fillCtrl`，`:1259`，520ms）驱动。

### 4.3 统一水系 glyph

`_MclashGlyphPainter`（`:2054`）/ 包装 `_MclashGlyph`（`:2018`）。三场景共用统一笔触（同 `size*.06`、圆端点）：

- **AI** = 水滴 + 滴落同心涟漪
- **流媒体** = 中心点 + 三圈扩散波纹
- **直连** = 两道反向交错水线在两端汇成柔和回环（去掉了机械刷新箭头）
- 三块各保留**一粒 `sand` 暖金高光**作为共享签名，把三块连成一套。
- glyph 放大占块高约 40%，glyph + 名贴近成组、副文下沉。

### 4.4 常驻人话副文（消灭静默失败）

- 关态常驻副文（`_restingDesc()`，`:1266`）：AI=`ChatGPT·Claude 等更稳` / 流媒体=`Netflix·油管 看片不卡区` / 直连=`国内站·网银 更快更稳`。
- 开态副文焊在方块上：常驻 `出口:🇺🇸 US · 123ms`（`:1611`，取自 `lane.target` + `delayProvider`）；`_busy` 显 `开启中…`（`:1579`）。
- 确实无节点 → 方块进入自解释态 `⚠ 暂无可用节点\n先去日常代理测速`（`:1590`），杜绝静默失败。

### 4.5 跟随光标轻提示（历史，v7 已移除）

v5~v6 曾用跟随光标的 `_LaneCursorTooltip`，v7（`fbfffa7`）改为**常驻人话副文**后整套删除。冻结版**无 tooltip**。

### 4.6 关国内直连二次确认

关闭国内直连弹确认框（`:1310`）：标题 `确定关闭国内直连?`、正文 `关掉后国内网站、网银可能要绕代理,变慢或打不开。确定吗?`、按钮 `仍然关闭` / `保持开启`。AI / 流媒体关闭不确认（不危险）。

### 4.7 三块一键开

`enableLane`：流媒体无默认国家时取 `laneAllCandidates` 第一个可用节点直接开，**不再弹选择器**（统一"一键开"体验）。

### 4.8 标题

`常用场景`（`:1179`）+ 灰字 `· 一键配好`（`:1187`）。早期为「场景分流 可同时开」，v7 改此。前置条件提示 `⚠️ 需先开启「日常代理」或「深度代理」,分流才生效`（`:1215`）。

---

## 5. 网速 / 模式卡 / onboarding

### 5.1 网速「实时折线」

`_MclashNetworkSpeedCard`（`:4017`），标题 `网络速度` + 副 `实时折线`（`:4065`/`:4075`）。
注：v1（`9f1b8ae`）曾把折线换成液面水位 `_MclashWaterLevel`，v3（`46a591d`）**还原为原版 LineChart 折线图**并删除水位实现——冻结版是折线，不是水位。卡片用 `panelDeep`（下潜玻璃）。

### 5.2 模式卡

`BeginnerModeCard`（`:3627`）/ 面板 `BeginnerModePanel`（`:3589`）。日常 / 深度两张模式卡 + 自定义入口卡 `BeginnerCustomModeCard`。激活态用 `glow` 青色 glyph + `_MclashPanel(isSelected:)` 高亮。

### 5.3 onboarding 引导卡

`三步开始上网`（`:940`）：① `添加一个订阅`（`:962`）② `挑一个节点`（`:973`）③ `开启日常代理`（`:982`）。空状态可点，完成显 `已完成`，可 `跳过`。

---

## 6. 紧凑布局

整体经 v8（约 -15%）+ v9（再约 -5~6%，累计约 **-20%**）压缩，让适中窗口一屏看全。

- 主间距杠杆 `spacing`：`14.mAp → 12（v8）→ 11（v9）`，一处统驭顶层 padding / 卡间距 / 网格间距。
- 圆角同比缩：首页面 `28→22`、Hero/面板 `26→20`、场景方块 `24→18`、状态 pill `18→14`。
- Hero 水体 `168→142→134`。
- **底部对齐**（v9/v10）：网速卡（左）与套餐余量卡（右）**底边对齐**。做法：三卡统一 fit-content（不设 `mainAxisCellCount`），用卡内 `SizedBox` 固定高度作唯一高度源——左 = 右 = `_kNetworkDetectionCardHeight(92) + spacing(11) + getWidgetHeight(2)`。v10 把国家检测卡高度从 `getWidgetHeight(1)=80` 改为文件级常量 `_kNetworkDetectionCardHeight=92`，修国旗 36 + 两行文字 + padding 约 91 的 11px 底部溢出，同时保持对齐。
- 守住下限：正文 ≥12、副文 ≥10、触控目标（IconButton 30/16、状态点 10）不再缩。

---

## 7. 性能策略（用户硬指标）

- **单 AnimationController / 区域**：Hero 全部水动效（液面 + 浮标上浮/晃动/渐隐 + 横向漂移亮点 + 流动水线在场度；v1.0.1 前为注入光柱 + 白光在场度）**共用 1 个** `_controller`（`:2617`，注释 `:2615`）；场景方块注水共用 `_fillCtrl`（`:1259`）；背景焦散 `_MclashCaustics`（`:3398`）单 controller（11s，`:3416`）。
- **静止态降速 / 停 vsync**：Hero ticker idle `_idlePeriod=14s`（`:2618`）/ active `_activePeriod=7s`（`:2619`），仅状态变化时 `..stop()..repeat()` 重设（`:2707`）。网速水位（历史实现）无流量时 `stop` ticker、CPU 归零。
- **RepaintBoundary 隔离**：Hero（`:2838`）、每个场景方块（`:1376`）、网速卡（`:4049`）、品牌头、焦散层各自隔离，互不连累重绘。
- 所有 painter `shouldRepaint` 精确按动画值 / 状态 / 主题返回；CustomPaint 一律给明确 size、`size.isEmpty` 早退；GPU 友好绘制（gradient / path / circle），无逐像素循环；复用 `disableAnimations` 尊重系统降级。

---

## 8. 关键自绘组件清单（文件:行）

文件均为 `lib/custom/beginner_home.dart`。

| 组件 | 行号 | 职责 |
|---|---|---|
| `_MclashTheme` | 3517 / `of` 3549 | 全部色板 token（深海三层 / 玻璃三级 / ink / 水色三签名） |
| `_MclashHomeSurface` | 2434 | 顶亮→底暗深海垂直渐变背景 |
| `_MclashBrandHeader` | 2503 | 品牌头 `Mclash` + `morewater waterline` |
| `_MclashHeroShell` | 2558 | Hero 外壳（透下 glow + 激活外发光） |
| `_MclashConnectionHero(State)` | 2604 / 2612 | Hero 水体，单 controller 驱动全部水动效 |
| `_WaterlinePainter` | 3102 | 发光液面 + 流动水线 gate（v1.0.1 已连接态浮现）+ 浮标 + 横向漂移亮点（v1.0.1 删注入光柱） |
| `_HeroFloater` / `_buildHeroFloaters` | 3026 / 3056 | 海底品牌浮标模型与构建（场景联动） |
| `_LaneSection` | 1144 | 「常用场景」卡（标题 + 三方块） |
| `_LaneTile(State)` / `_LaneTileBody` | 1241 / 1250 / 1408 | 场景方块（深海玻璃 + 注水 + 一键开） |
| `_LaneFillPainter` | 1638 | 水位线状态语言（注水 / 静水） |
| `_LaneStatusText` | 1542 | 方块状态文字（出口 / 开启中 / 暂无节点） |
| `_LaneNodeLine` | 1812 | 节点出口 / 实时延迟 / 换节点行 |
| `_MclashGlyph` / `_MclashGlyphPainter` | 2018 / 2054 | 统一水系 glyph（AI 水滴 / 流媒体波纹 / 直连回环 + sand 高光） |
| `_MclashCaustics(State/Painter)` | 3398 / 3407 / 3448 | 背景常驻焦散光斑（3 层 sin 漂移，透明 3~4%，11s） |
| `_MclashGrainPainter` | 3375 | 颗粒质感 |
| `_MclashPanel` | 2901 | 通用玻璃面板（isSelected 高亮） |
| `_MclashMetricPill` / `_MclashStatusDot` | 2952 / 2998 | Hero 状态药丸 / 状态点 |
| `_MclashNetworkSpeedCard` | 4017 | 网速「实时折线」卡（panelDeep） |
| `_MclashNetworkDetectionCard` | 4110 | 国家检测卡（高度常量 `_kNetworkDetectionCardHeight=92`） |
| `_MclashTrafficUsageCard` | 4190 | 套餐余量 / 本机流量卡 |
| `_MclashPrimaryAction` | 3976 | 主行动按钮 |

---

## 9. 复刻 / 维护要点（给接手者）

1. **改色先改 `_MclashTheme`**（`:3549`）——单一来源，全页联动。别在 painter 里散写硬编码色。
2. **加动画前先问"能不能挂到现有 controller"**——硬指标是单 controller/区域；新增 controller 前确认现有 tick 不能复用。
3. **CustomPaint 必给明确 size + `size.isEmpty` 早退 + 包 RepaintBoundary + 精确 `shouldRepaint`**——这是全套的纪律，破坏会掉帧。
4. **场景方块布局必须有界**（`IntrinsicHeight + Row/Expanded`）——历史上 `Row(stretch)` 在 `SingleChildScrollView` 无限高约束下导致首页全白，详见 `dev-notes-lessons.zh-CN.md`。
5. **状态差异要多维度**（水位高度 + 文字 + 颜色），不靠颜色单一维度，照顾可读性与色弱。
6. **文案集中在 `design-copy-archive.zh-CN.md`**，改文案 / 做 i18n 从那里入手。
</content>
</invoke>
