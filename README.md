# ELKFileSaver - 南网 eLink 聊天文件导出插件

长按导航栏标题 1.5 秒 → 隐藏工具箱 → 文件导出 / 水印去除。
UI 上完全无痕，外人不可见。

> 支持两种安装方式：
> 1. **TrollStore（巨魔）+ TrollFools**：iOS 14 ~ 17.0，无需越狱
> 2. **企业证书签名（LCSIGN）+ 官方原包预注入**：iOS 17+ / iOS 27.3 已验证（见下方「iOS 27 企业证书方案」）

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

## iOS 27 企业证书方案（LCSIGN 签名，已验证成功）

适用于无法使用 TrollStore、只能用企业证书签名的设备（新手机 iOS 27.3 实测通过）。

### 关键结论（避坑）

1. **必须使用官方原包**
   - 官方分发页：`https://app.csg.cn:8801` → iOS 版 → getplist → realdownload
   - 文件名形如 `weworklocal_bazel_3.5.0.16160_iphone_..._upload.ipa`
   - 不要用第三方改过的包（通常缺少主包 `embedded.mobileprovision` / `_CodeSignature/CodeResources`、`Info.plist` 被改、还带 `.Dump_GBLW.txt` 水印）

2. **注入位置：`Frameworks/App.framework/App`**
   - 给 `App.framework/App` 增加一条 `LC_LOAD_WEAK_DYLIB @rpath/ELKFileSaver_vXX.dylib`
   - dylib 放到 `Payload/wework.app/Frameworks/ELKFileSaver_vXX.dylib`
   - **主程序 `wework`、`Info.plist`、`embedded.mobileprovision` 保持原样不动**

3. **「当前客户端不合法，请在官方渠道下载」的根因与绕过**
   - 启动调用链：`application:didFinishLaunchingWithOptions:` → `doLightLaunchingTask:` → `initWindowAndRootView:` → `doHeavyLaunchingTask:` → **`-[AppDelegate checkAppSignature]`** → **`-[AppDelegate p_showAlertAndExitAppAfterCheck]`**
   - 弹窗载体：`MZFormSheetWindow` / `MZFormSheetController` 内的 `WWKAlertStyleAlertViewController`（`QMUILabel` + `QMUIButton`），文案 key：`WWLK$::LOCAL::INVALID_CLIENT` / `WWLK$::BUTTON::OK`
   - `checkAppSignature` 会读取 `wework_custom_build.config` 中的 `EnableRecodeSign` / `EnableRecodeSignCheckFileExist` / `ReleaseTeamId`，并检查主包 `embedded.mobileprovision` 的 TeamID 是否匹配
   - LCSIGN 签名会改动主程序（添加 `LC_RPATH @executable_path`、双 CodeDirectory，主程序体积变大）并重写 `Info.plist`（转 binary plist、修改文件共享 key），会触发该校验
   - **v32+ 已内置绕过**：在 dylib 构造器里将 `-[AppDelegate checkAppSignature]` 替换为空实现，不再弹窗也不退出

### 操作步骤

1. 取得**官方原包 IPA**（不要用改包）
2. 把 `ELKFileSaver_v32+.dylib` 预注入到官方包的 `App.framework/App`（只加弱加载依赖 + dylib 文件）
3. 用 **LCSIGN** 签名：
   - 保持固定的签名设置（不要混用其他签名工具）
   - 不需要再用签名工具内置的"注入 dylib"功能
4. 手机上安装后打开 eLink：
   - 应弹出 `🐱 喵喵插件 v32` 弹窗
   - 不再出现「当前客户端不合法，请在官方渠道下载」
   - 进入聊天页，长按导航栏标题 1.5 秒 → 工具箱 → 文件浏览器 / 导出 / 水印

### 注意

- 必须使用 **v32 或更高版本**（带 `checkAppSignature` 绕过）；旧版 v24~v31 在 LCSIGN 签名下会弹「当前客户端不合法」后闪退
- 若以后 eLink 更新，需要重新注入并确认 `-[AppDelegate checkAppSignature]` 仍在；如果又弹「不合法」，说明校验逻辑有变化，需要重新分析
- 本地校验绕过不代表服务端没有风控，请自行评估账号风险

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

**Q: iOS 27 企业签/LCSIGN 安装后弹「当前客户端不合法，请在官方渠道下载」并闪退？**
A: 升级到 **v32+**（内置绕过 `-[AppDelegate checkAppSignature]`），并使用**官方原包**作为底包，只注入到 `App.framework/App`，主程序 `wework` 不要改。详见上方「iOS 27 企业证书方案」。

---

## 免责声明

### 一、使用目的
本软件（喵喵插件）仅供个人学习、研究 iOS 应用注入技术之用。
严禁用于商业用途、非法获取他人信息或违反任何法律法规的行为。

### 二、责任限制
本软件按「现状」提供，不提供任何明示或暗示的担保，
包括但不限于适销性、特定用途适用性及非侵权性担保。
在任何情况下，开发者均不对因使用本软件而产生的
任何直接、间接、附带、特殊或后果性损失承担责任。

### 三、知识产权
用户应对其使用的 App 拥有合法授权。本软件不修改
目标 App 的网络通信协议，仅读取 App 沙箱中用户有权访问的文件。

### 四、合规义务
使用本软件即视为用户承诺遵守：
1. 中华人民共和国《网络安全法》《数据安全法》《个人信息保护法》；
2. 南方电网公司及相关单位的信息安全管理制度；
3. 目标 App（南网 eLink）的用户协议及使用条款。

### 五、用户承诺
用户使用本软件即表示已理解并同意：
- 自行承担使用本软件的全部风险；
- 不将本软件用于任何违法或损害第三方权益的行为；
- 如因使用本软件引发的任何纠纷或法律问题，均由使用者自行负责。

### 六、声明效力
本声明构成您与开发者之间的完整协议。
如本声明的任何条款被认定为无效，其余条款仍具有完全效力。
开发者保留随时更新本声明的权利，恕不另行通知。
