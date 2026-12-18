# QuickDoc v1.8.5

## 更新内容

- 支持通过 Homebrew 管理 QuickDoc 的安装、升级与卸载，并在软件内为 Homebrew 安装用户提供更新命令引导。

### Homebrew 常用命令

```bash
# 添加 tap 并安装
brew tap SkyImplied/tap
brew install --cask quickdoc

# 或一行直接安装
brew install --cask SkyImplied/tap/quickdoc

# 升级
brew upgrade --cask quickdoc

# 卸载
brew uninstall --cask quickdoc

# 卸载并清除本地配置
brew uninstall --cask --zap quickdoc
```
