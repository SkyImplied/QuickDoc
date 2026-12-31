# QuickDoc v1.9.0

## 中文

### 更新内容

1. **升级右键菜单内置文件类型至最新格式**（修复 #29）：
   - **Word (`.docx`)**：升级为现代 Microsoft 365 OOXML 结构（`compatibilityMode="15"`、完整样式/主题/配置部件与 Aptos Office 主题），默认以最新格式打开，不再进入兼容模式并恢复辅助功能支持。
   - **Excel (`.xlsx`)**：补齐现代工作簿样式、主题与结构配置（`defaultThemeVersion="202300"`、`Aptos Narrow`）。
   - **PowerPoint (`.pptx`)**：升级为现代 16:9 宽屏演示文稿，采用 Aptos Office 主题并内置完整 11 种标准幻灯片版式。
   - **CSV / HTML / RTF**：CSV 改用带 UTF-8 BOM 的 RFC 4180 格式以避免 Excel/Numbers 中文乱码；HTML 升级为标准 HTML5 模板（含 `viewport` 与按语言自动匹配 `lang`）；RTF 补齐现代字体表与 Unicode 头部配置。
2. **优化应用内检查更新体验**：在 GitHub API 触发请求频率限制时，支持从 Releases 页面兜底解析安装包校验值，并提供更清晰的多语言限流提示。

---

## English

### What's New

1. **Upgraded Built-in Context Menu File Types to Modern Formats** (fixes #29):
   - **Word (`.docx`)**: Upgraded to a complete Microsoft 365 OOXML template (`compatibilityMode="15"`, full styles/settings/theme parts, and the Aptos Office Theme) so new documents open natively without Compatibility Mode and support modern accessibility features.
   - **Excel (`.xlsx`)**: Upgraded with modern workbook styles, theme, and worksheet metadata (`defaultThemeVersion="202300"`, `Aptos Narrow`).
   - **PowerPoint (`.pptx`)**: Upgraded to a modern 16:9 widescreen template with the Aptos Office Theme and all 11 standard slide layouts.
   - **CSV / HTML / RTF**: CSV now uses UTF-8 with BOM (RFC 4180) to avoid CJK garbling in Excel/Numbers; HTML uses modern HTML5 boilerplate with `viewport` and dynamic `lang`; RTF includes a standard font table and Unicode-ready header.
2. **Improved In-App Update Reliability**: Added HTML fallback digest parsing from GitHub Releases when the GitHub API is rate-limited, along with clearer localized rate-limit guidance.
