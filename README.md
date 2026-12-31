<p align="center">
  <img src="docs/icon.png" width="104" height="104" alt="收一收图标">
</p>
<h1 align="center">收一收</h1>
<p align="center">把不常用的 Mac 菜单栏图标收起来。需要时，鼠标停一下就能找到。</p>
<p align="center">
  <strong><a href="https://github.com/tzrj0/ShouYiShou/releases/download/v2.1.1/ShouYiShou-2.1.1-macOS-arm64.zip">下载 Mac 版 2.1.1</a></strong>
  · <a href="https://github.com/tzrj0/ShouYiShou/releases/latest">版本说明</a>
  · <a href="docs/guide.md">使用指南</a>
  · <a href="docs/README.en.md">English</a>
</p>

<p align="center">
  <a href="https://github.com/tzrj0/ShouYiShou/releases/download/v2.1.1/ShouYiShou-demo.mp4">
    <picture>
      <source media="(prefers-reduced-motion: reduce)" srcset="docs/hover-original.png">
      <img src="docs/demo.webp" width="820" alt="点眼睛隐藏 Claude，悬停四格按钮查看图标，移开收起，右键将 Claude 恢复到菜单栏">
    </picture>
  </a>
  <br><sub>15 秒动画演示 · <a href="https://github.com/tzrj0/ShouYiShou/releases/download/v2.1.1/ShouYiShou-demo.mp4">下载高清 MP4 (1080p, 60 fps, 3.8 MB)</a></sub>
</p>

## 第一次使用

适用于 **macOS Tahoe 26**。下载包为 Apple 芯片版，在 macOS 26.5.1 上测试。应用使用本机临时签名（ad hoc），尚未经过 Apple 公证。macOS 可能会阻止首次打开。你也可以从源码构建。

1. 解压下载包，把「收一收.app」移到「应用程序」并打开。
2. 在「菜单栏全览」里，点应用右侧的眼睛隐藏图标。新应用沿用系统设置，无需逐个添加。
3. 把鼠标停在菜单栏右上角的**四格按钮**上。移入浮窗可点按图标，移开自动收起。右键点图标可选「恢复到菜单栏」。

<p align="center">
  <img src="docs/macos-overview.png" width="730" alt="菜单栏全览。当前 12 个应用，8 个图标已隐藏。">
  <br><sub>macOS Tahoe 26.5.1 实机截图。12 个应用中，8 个图标已隐藏。</sub>
</p>

## 菜单栏放不下时

<p align="center">
  <img src="docs/hover-original.png" width="664" alt="悬停时展开隐藏图标，图标下方显示应用名称">
</p>

- **悬停浮窗**会把已隐藏的图标和确认放不下的图标分组。只想看自己隐藏的项目，可以在齿轮设置里关闭「悬停时也显示放不下的图标」。
- 需要频繁切换应用时，点**「固定图标栏」**可以常驻一条可移动的图标栏。你也可以选择只补齐放不下的图标。
- 按 **⌘F** 搜索应用，或在「已隐藏」里点划线的眼睛恢复图标。多个图标共用系统开关时，应用会列出关联项并请你确认。

## 权限与恢复

隐藏、恢复和悬停查看都可以在未授予辅助功能和屏幕录制权限时使用。收一收在本机运行，没有联网代码。

| 可选权限 | 开启后能做什么 |
| --- | --- |
| 辅助功能 | 识别图标位置，尝试在点按时打开原菜单。部分 App 只支持打开应用。 |
| 屏幕录制 | 更新单个菜单栏图标的本机快照。消息角标可能过时。没有快照时使用应用图标。 |

**退出收一收后，隐藏设置仍会保留。** 停用前可点「恢复我隐藏的图标」，或前往「系统设置 → 菜单栏 → 允许在菜单栏显示」手动调整。

收一收会修改 macOS 26 的菜单栏偏好记录。这个格式可能随系统更新发生变化。遇到无法识别的格式时，应用会停止写入。更多细节见[使用指南](docs/guide.md)。

## 从源码构建

需要带 macOS 26 SDK 的 Xcode 命令行工具。构建脚本按当前 Mac 的架构编译，无需安装第三方依赖。

```sh
git clone https://github.com/tzrj0/ShouYiShou.git
cd ShouYiShou
./build.sh
open build/收一收.app
```

运行布局、悬停时序和菜单栏记录解析检查。测试使用单独的应用标识符。

```sh
./build.sh build --check
build/MenuFoldCheck.app/Contents/MacOS/MenuFold --preview-test
```
