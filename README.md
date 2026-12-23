# SoundWave TouchBar · 声浪

把 Mac 正在播放的声音变成 Touch Bar 和全屏画面上的实时可视化。项目使用原生 Swift、AppKit、Accelerate/vDSP、Core Audio 和 ScreenCaptureKit 构建，不依赖 Electron 或虚拟声卡。

> **我是新手，有 bug 敬请谅解。**
>
> 完整播放控制、封面读取和同步歌词目前仅支持 **Apple Music**；其他播放器主要用于系统音频可视化和兼容回退。

[![点击封面观看 SoundWave TouchBar 28 秒宣传视频](https://github.com/zjr0809/soundwave-touchbar/releases/download/v1.0.0/soundwave-touchbar-promo-poster.png)](https://github.com/zjr0809/soundwave-touchbar/releases/download/v1.0.0/soundwave-touchbar-promo.mp4)

🎬 [观看 28 秒宣传视频（1080p）](https://github.com/zjr0809/soundwave-touchbar/releases/download/v1.0.0/soundwave-touchbar-promo.mp4)

![壁纸回响模式预览](docs/assets/wallpaper-example.png)

## 直接下载安装

不安装 Xcode 也可以直接使用：

1. 前往 [GitHub Releases](https://github.com/zjr0809/soundwave-touchbar/releases/latest)。
2. 下载 `SoundWaveTouchBar-macOS-universal.zip`。
3. 解压并打开 `SoundWaveTouchBar.app`。
4. 应用采用本地临时签名；如果 macOS 提示无法验证开发者，请右键应用图标并选择“打开”。
5. 首次运行时允许“系统音频录制”；使用完整播放与歌词功能时允许控制 Apple Music。

发布包同时支持 Apple Silicon 与 Intel，最低要求 macOS 13。

## 功能

- **16 种实时可视化**：声浪、LED 柱、中心对称、双峰、脉冲、音块矩阵、液态声波、流星频谱、棱镜光带、赛博火焰、音域烟花、回响涟漪、极光帘幕、星河漩涡、声波双螺旋、壁纸回响。
- **14 套配色**：彩虹、落日、海洋、霓虹、冰川、极光、赛博、樱花、熔岩、星河、糖果、封面取色、极简白、自定义双色。
- **跨应用常驻 Touch Bar**：切换到浏览器、哔哩哔哩或其他播放器后仍显示；退出应用时恢复系统 Touch Bar 模式。
- **全宽自适应布局**：根据实体 Touch Bar 可用宽度自动铺满，不依赖固定屏幕分辨率。
- **播放控制**：Touch Bar 左侧上一首、中间播放/暂停、右侧下一首；全屏卡片提供完整按钮。
- **全屏可视化**：单击窗口顶部预览进入，单击画面或按 `Esc` 退出。
- **封面与同步歌词**：支持 Apple Music 元数据、专辑封面、三行全屏歌词和单行 Touch Bar 歌词；歌词匹配 LRCLIB。
- **封面取色**：背景、频谱、进度条和歌词可使用当前封面的主色与辅助色；没有封面时使用协调的随机配色。
- **彩色背景开关**：可选择“封面取色”或“随机颜色”，也可完全关闭主题背景。
- **可拖动进度和音量**：歌曲进度条可跳转播放位置；悬停音量按钮会展开为系统音量条。
- **后台运行与防休眠**：关闭窗口后继续运行；可视化期间保持 Touch Bar 高位亮度和系统唤醒状态。
- **纯系统输出采集**：不使用麦克风。macOS 14.2+ 使用 Core Audio Process Tap，macOS 13–14.1 使用关闭麦克风的 ScreenCaptureKit 音频回退路径。

## Touch Bar 机型与系统兼容性

- 应用为 **Universal Binary**，同时支持 Apple Silicon 与 Intel。
- 最低系统版本为 **macOS 13 Ventura**。
- 可完整体验的 Touch Bar 机型包括运行 macOS 13 及以上的 2017–2022 款 MacBook Pro，包括 13 英寸 Intel、13 英寸 M1/M2 以及 15/16 英寸 Intel Touch Bar 机型。
- 2016 款 Touch Bar MacBook Pro 最高只能运行 macOS 12，而系统级音频捕获和 Process Tap 接口在 macOS 13/14.2 才可用，因此不在原生系统音频捕获支持范围内。
- 没有实体 Touch Bar 的 Mac 可以使用窗口预览和全屏模式。

更完整的兼容性说明见 [docs/COMPATIBILITY.md](docs/COMPATIBILITY.md)。

## 从源码构建

需要完整 Xcode 和 Swift 5.9 或更高版本：

```bash
chmod +x scripts/build_app.sh
scripts/build_app.sh
```

脚本会：

1. 生成应用图标。
2. 编译 `arm64 + x86_64` 通用二进制。
3. 组装 `outputs/SoundWaveTouchBar.app`。
4. 执行临时签名与校验。
5. 生成 `outputs/SoundWaveTouchBar-macOS-universal.zip`。

运行测试：

```bash
swift test
```

## 使用方法

1. 启动应用并允许“系统音频录制”。
2. 点击窗口顶部预览可进入全屏可视化。
3. 使用 Apple Music 时，在首次弹窗中允许应用控制 Apple Music。
4. 点击窗口左上角红色关闭按钮后，应用仍在后台运行；可从菜单栏波形图标重新打开设置或真正退出。
5. 视觉样式、配色、背景、歌词开关和灵敏度等设置会自动保存到当前用户的 `UserDefaults`。

## 权限与数据

- 不请求麦克风权限，不创建麦克风流，不上传音频。
- 系统音频只在本机内存中做 FFT 分析和绘制。
- Apple Music 曲名、歌手、专辑、进度和封面通过本机自动化接口读取。
- 同步歌词会向 [LRCLIB](https://lrclib.net/) 发送歌名和歌手查询。
- 当 Apple Music 曲目没有内嵌封面时，可使用 iTunes Search 获取匹配封面。
- 封面和歌词仅在当前会话内临时缓存；换歌或停止播放后会删除对应文件。
- 项目**不需要任何 API Key**，仓库中不应提交 `.env`、私钥、签名证书或访问令牌。

详见 [PRIVACY.md](PRIVACY.md) 和 [SECURITY.md](SECURITY.md)。

## 技术说明

- `ProcessTapAudioCapture.swift`：macOS 14.2+ 纯系统输出采集。
- `SystemAudioCapture.swift`：macOS 13–14.1 ScreenCaptureKit 兼容路径。
- `SpectrumAnalyzer.swift`：Accelerate/vDSP FFT 与对数频段映射。
- `SpectrumRenderer.swift`：16 种可视化、封面背景、粒子与歌词叠加。
- `TouchBarController.swift`：系统模态全宽 Touch Bar 与播放热区。
- `NowPlayingService.swift`：Apple Music / MediaRemote 元数据、播放控制、歌词和封面。
- `ArtworkTheme.swift`：封面取色、模糊背景和随机协调配色。

### 私有系统接口

跨应用常驻 Touch Bar、隐藏 Control Strip、最大亮度和防变暗使用了 AppKit、DFRFoundation、DFRBrightness 与 MediaRemote 的非公开接口，这是 Pock、MTMR 等常驻 Touch Bar 工具的常见做法。

因此：

- 适合本地构建和分发给自己的设备。
- 不能提交 Mac App Store。
- macOS 大版本升级后私有接口可能变化。
- 系统自动化与屏幕/音频录制权限可能需要在应用重新签名后重新确认。

## 参与贡献

欢迎提交 Issue 或 Pull Request。提交前请运行 `swift test`，并确认没有加入个人路径、API Key、签名证书或未经许可的媒体资源。

## License

[MIT](LICENSE)
