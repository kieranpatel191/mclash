# Mclash 产品官网

域名：`https://mclash.morewater.top/`。

AppOps 负责签名门禁、安装包版本归档、VPS/NAS 同步、发布记录。首次使用 managed 模式建立域名和 HTTPS；此后使用 existing 模式维护本目录的项目专属网页。

## 修改网页

首页、安装帮助、架构与版本分别位于 `index.template.html`、`guide.template.html`、`architecture.template.html`。共享导航和页脚独立为模板，样式和交互位于 `assets/`。编辑后执行：

```bash
python3 website/publish.py preview
PLAYWRIGHT_MODULE=/path/to/playwright node website/check-page.cjs
/Users/dalan/.codex/skills/appops/scripts/appops website mclash --dry-run
/Users/dalan/.codex/skills/appops/scripts/appops website mclash
```

`publish.py` 读取已发布的不可变 release.json 生成真实版本、北京时间发布日期、下载链接、文件大小和校验值，使用 AppOps 的站点切换及失败回退方法发布。离线预览优先复用本地正式发布账本；没有正式记录时才标记为候选。网页产物位于 `dist/website/`。图标来源为 `exported-assets/` 中的 Mclash 品牌资产。

`verify` 按字节核对线上三页、清单、图标、JS/CSS 和依赖，再核对不可变版本清单、校验文件与安装包可达性。失败时发布脚本切回前一站点。网站发布不重建或替换客户端。

产品文案依据见 `research/product-facts.md`，设计约束见 `DESIGN.md`。Three.js 和 Lucide 本地托管，许可证保留在 `vendor/`。交互演示只使用示意数据，不读写系统代理、订阅或真实网络状态。

## 更新应用

先更新项目版本、`website/VERSION`、`website/release-notes.txt` 以及对应兼容性文案，再走 AppOps release 预演与 submit。已有完成签名、公证的制品可使用 `--skip-build`，不会跳过 verifyCommands。

当前正式版 `0.9.1+2026100202`，发布日期 `2026-10-02`，DMG SHA-256 为 `f900956d75e5907ed0b432ae6c1117514efc88828330ac08eeb2e7775381bc75`。发布任务 `20261002-201557-21b8998f` 已成功。以后版本以 AppOps 不可变清单为准。

桌面和移动端视觉检查覆盖 320、390、768、1024、1440、1920 像素宽度的三页、主要演示状态、复制、移动导航、减少动态和无 JS 降级。Three.js 检查实际画布像素、品牌颜色、逐帧变化和图标与文案重叠情况。可设置 `CHECK_URL=https://mclash.morewater.top/` 检查线上页面，或 `CHECK_WIDTH=320` 针对某一视口复查。截图和报告位于 `work/website-20261002/`。
