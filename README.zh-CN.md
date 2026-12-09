<h1 align="center">
  <img src="assets/branding/readme-logo.webp" alt="Denial Logo" width="64" height="64" align="absmiddle">&nbsp;&nbsp;Denial
</h1>

<p align="center">
  <strong><a href="https://github.com/denialwm/denial">Denial</a> 的类 Windows 堆叠桌面分支 —— 基于 Flutter 原生渲染的 Wayland 合成器与桌面环境。</strong>
</p>

<p align="center">
  <a href="https://github.com/Hachimi2333/denial/tree/custom"><img alt="默认分支：custom" src="https://img.shields.io/badge/branch-custom-8b5cf6?style=flat-square"></a>
  <a href="https://github.com/denialwm/denial"><img alt="上游仓库：denialwm/denial" src="https://img.shields.io/badge/upstream-denialwm%2Fdenial-52525b?style=flat-square"></a>
  <a href="LICENSE"><img alt="许可证：GPL-3.0-or-later" src="https://img.shields.io/badge/license-GPL--3.0--or--later-blue?style=flat-square"></a>
</p>

<p align="center">
  <a href="README.md" lang="en">English</a> | <strong>简体中文</strong>
</p>

## 简介

本仓库是 [Denial](https://github.com/denialwm/denial)（由 Doctor Logix 创建的 Rust/Smithay Wayland 合成器，搭配嵌入式 Flutter 桌面外壳与 GPUI 系统应用）的个人定制分支。

上游 Denial 更偏向平铺与滚动布局工作流；本分支的开发方向是将其打磨为默认**类 Windows 风格的堆叠桌面环境**——在完整保留 Denial 原生毛玻璃视觉语言、流畅动效与上游同步能力的前提下，补齐传统浮动窗口交互体验并修复日常使用中的窗口 Bug。

## 相对上游的改动

### 桌面体验与窗口管理

- **默认堆叠工作流**：默认使用堆叠（Stacking）窗口管理，并在 GPUI 设置与欢迎页中隐藏平铺/滚动布局切换及滚动专属选项。
- **内置底部任务栏与精简顶部监控栏**：通过 `git subtree` 将官方 [`denial_taskbar`](plugins/denial_taskbar) 接入为内置默认底部任务栏（支持在设置中实时切换图标居中/左对齐）；将 [`denial_top_bar`](plugins/denial_top_bar) 精简为可独立开关的顶部监控栏，仅保留媒体播放、GPU 与 CPU 状态，与任务栏零重复。
- **Aero Snap 贴边/四角分屏与毛玻璃预览**：拖拽窗口至屏幕左右边缘触发半屏分屏、四角触发四分之一分屏、顶部边缘触发最大化，配有 Denial 原生毛玻璃预览与过渡动画。
- **传统浮动窗口细节完善**：
  - 默认开启窗口标题栏与零边距最大化（`windowFrames = true`、`maximizePadding = 0`），内置标题栏支持 3 项毛玻璃右键菜单（还原/最大化、最小化、关闭）。
  - 新打开的浮动窗口采用智能居中级联放置。
  - 在兼容 Denial 原有快捷键的基础上，补充 `Alt+Tab` / `Alt+Shift+Tab`、`Alt+F4`、`Super+D`（显示桌面）、`Super+I`（打开设置）等常用快捷键并完成配置迁移。

### Bug 修复

- **CSD 标题栏与 GTK 三键布局**：正确遵循 `xdg-decoration` 的 `ClientSide` 协商模式，未绑定该协议的 Wayland 客户端默认由客户端自绘标题栏，避免 Firefox、GTK、Electron 等应用出现双重标题栏；通过 `denial-portal` 与 GTK3/GTK4 主题同步统一下发 `:minimize,maximize,close` 三键布局。
- **最大化/分屏拖出还原尺寸**：直接拖动最大化或 Aero Snap 贴边窗口的标题栏超过 6 px 阈值后，自动按鼠标位置等比还原为正常浮动尺寸（若无更小记录则回退为工作区 75% 尺寸）。
- **CSD 最大化状态同步与 GTK 4 拖出修复**：修复 Flutter 帧回传相同 `ConfigureWindow` 时意外清除 `xdg_toplevel::State::Maximized` 导致还原按钮状态不同步的问题；拦截非全屏/非最大化状态下无效的 `Unfullscreen`/`Unmaximize` 请求，修复 GTK 4 拖拽标题栏前无条件发送 `unset_fullscreen` 导致贴边/四角窗口无法恢复原尺寸的问题。

### 工程架构与构建工作流

- **单仓 `git subtree` 管理**：`vendor/denial-apps/`、`vendor/gpui-touch/` 与 `plugins/denial_taskbar/` 均以 `git subtree --squash` 纳入仓内管理；`main` 保持为 `upstream/main` 的干净镜像，所有定制提交落在 `custom` 分支。
- **复用官方预编译 Flutter Engine**：通过 `packages.denialwm.org` GPG 验签复用官方 `denial-flutter-engine` 与 `denial-plugin-manager` 编译套件，无需下载 `depot_tools` 或从源码编译 40 GB+ 的 C++ 引擎。
- **自举 `.deb` 开发工具（[`tools/denial-custom`](tools/denial-custom)）**：在 GDM3 中注册为 `Denial-Hachimi2333` 会话（保留 `DesktopNames=Denial`），支持增量编译、`zstd` 极速打包、原子化 `apt` 安装、历史 `.deb` 秒级回滚、`SIGUSR1` 不注销原地热刷新 Flutter Shell，以及一键同步上游与各 subtree。

## Ubuntu 快速构建

安装好 [docs/CUSTOM_FORK.md](docs/CUSTOM_FORK.md#6-target-workstation-and-toolchain-baseline) 中列出的系统依赖与 Rust `1.98.0` 工具链后：

```bash
# 1. 首次初始化：验签并解压官方预编译 Flutter 引擎与编译套件
tools/denial-custom setup-kit

# 2. 本机全量编译（合成器 + Flutter Shell + 设置/Polkit/插件管理器 + plugin kit）
tools/denial-custom build --all

# 3. 打包本地 .deb 并原子安装
tools/denial-custom deb
tools/denial-custom install

# 4. 校验已安装的二进制、引擎 SHA-256、会话项与显卡探测状态
tools/denial-custom check
```

### 日常开发迭代

```bash
# 修改 Flutter Shell（dart_shell/、packages/、plugins/）—— 安装后原地热刷新，无需注销
tools/denial-custom build --shell --kit && tools/denial-custom deb && tools/denial-custom install && tools/denial-custom reload-shell

# 修改设置 / Polkit / 插件管理器（vendor/denial-apps/）—— 安装后重开对应应用生效
tools/denial-custom build --settings && tools/denial-custom deb && tools/denial-custom install

# 修改 Rust 合成器（compositor/）—— 安装后下次注销重登生效
tools/denial-custom build --compositor && tools/denial-custom deb && tools/denial-custom install

# 查看或回滚历史 .deb 版本
tools/denial-custom rollback
tools/denial-custom rollback <VERSION>

# 同步上游 Denial、vendor/ 子树与 plugins/denial_taskbar
tools/denial-custom sync-upstream
tools/denial-custom sync-taskbar
```

## 相关文档

- [Fork 技术参考（英文）](docs/CUSTOM_FORK.md) —— 分支拓扑、`git subtree` 同步机制、预编译引擎校验与 Ubuntu 26.04 环境基线
- [仓库开发规范](AGENTS.md) —— 构建边界、测试命令与安全约定
- [上游文档索引](docs/README.md) —— Denial 上游完整文档入口
- [架构说明](docs/architecture.md) —— 合成器与嵌入式 Flutter Shell 架构设计
- [从源码构建](docs/BUILDING.md) —— 完整编译 C++ Flutter/Skia 引擎的上游指南

## 许可证与版权声明

- **项目源代码**：延续 [GPL-3.0-or-later](LICENSE) 开源许可证；Denial 原项目的核心架构与版权归上游 [denialwm/denial](https://github.com/denialwm/denial) 与 Doctor Logix 所有。
- **README 动态 Logo**（[`assets/branding/readme-logo.webp`](assets/branding/readme-logo.webp)）：素材出自《鸣潮》角色达妮娅（Denia）同人动态表情包**《达妮娅捏捏表情包》**，来源页面为[呜哇小站（表情包仓鼠库）](https://emoji.wuwa.games/archives/daniya-emotelab-eyes-large-merged-20261005)（页面标注作者：鸣潮二创社区，约稿：Rhaast，工具：EmoteLab）。该素材遵循 **[CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/)** 许可协议（署名-非商业性使用-相同方式共享），仅适用于此 README 展示用动图素材，不影响本项目源代码的 GPL-3.0-or-later 许可协议。
