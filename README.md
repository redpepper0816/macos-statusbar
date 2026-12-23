# MacPulse

macOS 菜单栏实时系统性能监控工具。纯原生 Swift/AppKit 实现，无任何第三方依赖。

在菜单栏常驻显示 CPU 与内存占用，左键点击展开详细面板，右键打开菜单。

## 功能

菜单栏常驻显示：

```
[图标] 24%  68%
        ↑     ↑
       CPU   内存
```

鼠标悬停可看到网络上下行速率、内存明细与磁盘占用的完整提示。

左键点击图标展开详情面板，包含：

- **处理器** — 总占用条形图、最近 60 次采样的趋势折线、每核心占用网格（绿/橙/红分色）
- **内存** — 已用比例条（叠加缓存段）、App / 联动 / 压缩 / 缓存 / 交换区明细
- **负载与运行** — 1 / 5 / 15 分钟负载均值、开机时长
- **进程排行** — 可切换「按 CPU」或「按内存」排序，显示前 6 名
- **网络与磁盘** — 实时读写速率、系统盘容量

右键点击图标弹出菜单，可查看关于信息或退出应用。

## 截图

> 待补充

## 系统要求

- macOS 12.0 或更高版本
- 构建需要 Xcode 命令行工具（`xcode-select --install`）

## 构建

```bash
./build.sh
```

脚本会编译源码、以程序化方式生成应用图标、组装 `.app` 包并做 ad-hoc 签名。产物为 `MacPulse.app`。

## 安装

```bash
cp -R MacPulse.app /Applications/
```

之后从「启动台」或「应用程序」文件夹双击启动。应用不占 Dock、不显示窗口，启动后直接出现在菜单栏。

## 使用

| 操作 | 效果 |
|------|------|
| 左键点击菜单栏图标 | 展开/收起详情面板 |
| 右键点击菜单栏图标 | 打开菜单（关于 / 退出） |
| 鼠标悬停图标 | 显示完整数据提示 |

**退出方式**：右键点击菜单栏图标 → 「退出 MacPulse」。

## 实现说明

数据全部来自系统原生 API，不依赖任何第三方库：

| 指标 | 数据来源 |
|------|----------|
| CPU 占用 | `host_processor_info` |
| 内存构成 | `host_statistics64` + `vm.swapusage` |
| 网络速率 | `getifaddrs`（自动排除 lo0 / utun / awdl 等虚拟网卡） |
| 磁盘读写 | IOKit `IOBlockStorageDriver` 统计 |
| 进程占用 | `proc_listallpids` + `proc_pidinfo`（两次采样差分求 CPU 占用） |
| 负载与开机时长 | `getloadavg` + `sysctl` |

图标为程序化矢量绘制。菜单栏图标使用 template image，会自动适配浅色/深色菜单栏。

为降低后台开销，进程枚举与 IOKit 磁盘扫描仅在详情面板可见时执行。空闲状态下 CPU 占用约 0.4%，常驻内存约 55 MB。

## 项目结构

```
MacPulse/
├── build.sh                    构建脚本
├── Resources/
│   └── Info.plist              应用配置（LSUIElement 使其成为菜单栏应用）
└── Sources/
    ├── main.swift              程序入口
    ├── AppDelegate.swift       菜单栏项、弹窗、菜单与定时刷新
    ├── SystemMonitor.swift     系统指标采集（Mach / sysctl / IOKit）
    ├── ProcessTracker.swift    进程 CPU/内存统计 + 趋势环形缓冲
    ├── DetailPanelView.swift   详情面板布局
    ├── VisualComponents.swift  自绘控件（条形图、折线图、核心网格、列表）
    ├── IconFactory.swift       矢量图标绘制
    ├── Format.swift            数值格式化
    └── makeicon.swift          应用图标 PNG 生成器（构建时用）
```

## 许可

MIT