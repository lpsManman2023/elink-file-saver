# ELKFileSaver - 南网 eLink 聊天文件导出插件

长按导航栏标题 1.5 秒 → 隐藏工具箱 → 文件导出 / 水印去除。
UI 上完全无痕，外人不可见。

> 适用于 TrollStore (巨魔商店) + TrollFools 用户，iOS 14+，无需越狱。

---

## 功能特性

| 功能 | 说明 |
|------|------|
| 📁 文件浏览器 | 搜索 + 分类标签 + 长按预览 + 卡片列表 + 导出 |
| 🔍 快捷搜索标签 | 自动记录最近 5 次搜索，点一下即搜 |
| ✅ 已导出标记 | 导出过的文件显示 ✅，避免重复导出 |
| 📤 一键导出最新 | 隐藏菜单 → 直接导出最近文件 |
| 📦 多选 + ZIP 打包 | 批量导出，存而不压，UTF-8 文件名兼容 |
| 🔒 水印精准去除 | 预置 4 个水印类名，首次自动生效 |
| 🕵️ 水印标记 | 手动标记新水印类名 → 存 JSON 规则 → 永久生效 |
| 🙈 完全隐藏 | 无按钮、无图标，长按标题 1.5 秒激活 |
| 🎨 卡片化 UI | 文件列表圆角卡片 + 设置页分组卡片 + 时间段问候 |

---

## 激活方式

```
在任意聊天页面，长按导航栏中间的标题区域 1.5 秒：
┌──────────────────────────┐
│  🐱 喵喵工具箱           │
│                          │
│  📤 导出最新文件         │
│  📁 文件浏览器           │
│  🔒 隐藏水印 / 🔓 显示水印│
│  🕵️ 标记水印视图         │
│  取消                    │
└──────────────────────────┘
```

---

## 工作原理

```
eLink 文件存储在 App 沙箱：
  Documents/Profiles/*/Decript/   ← 已解密文件（扫描此目录）

插件扫描 Decript → 文件浏览器列出 → 导出前魔数验证（防加密 blob）
→ 分享菜单 → 保存到文件 ✅

水印：按类名精准隐藏，不碰文字内容，换账号不影响。
```

---

## 你需要准备

| 材料 | 说明 |
|------|------|
| 一个 GitHub 账号 | 免费注册: https://github.com/signup |
| iPhone 已装 TrollStore | iOS 14-16.x / 17.0 |
| iPhone 已装 TrollFools | 巨魔注入器: https://github.com/Lessica/TrollFools |
| 南网 eLink | 手机上已安装即可，不需要 IPA 文件 |

---

## 使用方法

### 第 1 步：Fork 仓库

点击右上角 **Fork** → 复制到你的 GitHub 账号。

### 第 2 步：编译 dylib

1. 进入你的 Fork 仓库 → **Actions**
2. 左侧选 **Build ELKFileSaver dylib** → **Run workflow**
3. 等 ~1 分钟 → 页面底部 Artifacts 下载 `ELKFileSaver_v24`
4. 解压得到 `ELKFileSaver_v24.x.dylib`

### 第 3 步：注入到 eLink

1. dylib 传到 iPhone（微信/QQ/AirDrop/爱思助手）
2. 打开 **TrollFools** → 选择 eLink → 注入 dylib
3. 完成 ✅

### 第 4 步：使用

1. 打开 eLink → 弹窗确认注入成功
2. **长按导航栏标题 1.5 秒** → 弹出工具箱
3. 浏览/搜索/导出文件，或开关水印

> 弹窗自动加时间问候，点「一天内别说了 🐱」可 24h 静音。

---

## 水印配置

首次注入自动预置 4 个水印类名（`WWKWatermarkView` 等），开关直接生效。

如果水印换类名：工具箱 → `🕵️ 标记水印视图` → 候选列表 → 选水印类 → 标记 → 永久生效。

规则文件：`~/Documents/meow_watermark_rules.json`（可手动编辑分享）。

---

## 文件格式支持

| 格式 | 导出 | ZIP |
|------|:---:|:---:|
| PDF | ✅ | ✅ |
| Word / Excel / PPT | ✅ | ✅ |
| 图片 (JPG/PNG/GIF等) | ✅ | ✅ |
| 视频 (MP4/MOV) | ✅ | ✅ |
| 音频 (MP3/M4A等) | ✅ | ✅ |
| 压缩包 (ZIP/RAR/7Z) | ✅ | ✅ |
| CAD (DWG/DXF/DGN) | ✅ | ✅ |
| 加密 blob (wwlocal AES) | ❌ 拦截 | ❌ |

导出前**魔数白名单验证**（12 种文档/媒体格式 + 兜底检测），非文档格式直接拦截。

---

## 升级版本

只改一处：

1. 打开 `VERSION` 文件 → 改数字（如 `24.5` → `25`）
2. Commit → Actions 重跑

dylib 文件名 / Artifact 名 / 弹窗标题 **全部自动更新**。

---

## 项目结构

```
elink-file-saver/
├── VERSION                       ← 版本号
├── .github/workflows/build.yml   ← GitHub Actions
├── dylib/
│   ├── entry.m                   ← 入口 + 弹窗 + 问候语
│   ├── ELKMenuHook.m             ← 隐藏菜单 + 水印
│   ├── ELKFileExporter.m         ← 文件浏览器 + ZIP + 导出
│   ├── ELKRuntimeHelper.m        ← 工具
│   └── Makefile                  ← 编译
├── build.sh                      ← 构建脚本
└── README.md
```

---

## 常见问题

**Q: 会封号吗？**
A: 纯本地操作，读取沙箱文件，不涉及网络协议，无法检测。

**Q: eLink 更新后还能用吗？**
A: 可以。更新 App 后 TrollFools 重新注入 dylib 即可。

**Q: 导出文件乱码或打不开？**
A: v24.3+ 已加入多重防护：只扫 Decript 目录 + 文件头魔数验证 + 加密 blob 拦截 + ZIP UTF-8 编码。

**Q: 支持 eLink 3.4.0 吗？**
A: 支持。所有版本通用，不依赖 IPA 文件。

**Q: 水印去除没效果？**
A: 工具箱 → `🕵️ 标记水印视图` → 手动标记当前页面水印类名即可。

---

## License

仅供学习和个人使用。请遵守南方电网公司相关政策。
