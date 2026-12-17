# 季伯 sileo 翻译 · 0.1.0-beta2

**实验版本；没有在目标设备安装、注入或实测。iOS 15.0–17.3.1 / 全系列机型是适配目标，不是已验证兼容性声明。**

## beta2 新增
- 系统「设置 → 季伯 sileo 翻译」增加「启用翻译」总开关，未保存过偏好时默认开启；损坏或无法读取的偏好会安全关闭。开关采用原子文件写入，两进程共用同一实现，失败会恢复实际状态并提示。
- 关闭后移除本插件的「译」按钮、取消当前请求并关闭本插件的阅读/授权面板，不动价格/安装按钮或其他弹窗；重新开启不会自动翻译。通过 Darwin 通知和 Sileo 回到前台时重读同步，若未生效请完全退出重开 Sileo。
- 默认开启不代表默认联网授权；MyMemory 首次同意、长按撤回、免费额度与接口全部保持不变。**这版没有切换国内接口，也不承诺无需代理即可连接。**关闭总开关不会清除已有隐私同意。
- 替换设置入口和面板图标为新绘制的青绿购物袋翻译图标；29/58/87px 同源；使用独立文件名降低旧图缓存干扰。
- 依赖 PreferenceLoader。偏好保存在 mobile 用户的 `Library/Preferences/com.jiboteng.sileotranslate.controls.plist`，不覆盖 Sileo 的账号、购买或授权数据。卸载不会主动清除此文件。

## 阅读行为
- 在 Sileo 原生插件详情页的价格/获取按钮左侧插入 40pt「译」按钮；不替换价格按钮、不发送购买/安装操作。
- 点击后读取当前“详情”或“更新日志”标签已加载的原生正文，打开独立的中文阅读面板。面板中可切换中文/原文、选择复制文字、取消请求、手动重试，关闭即回原页面。**不是在原排版中直接替换每个英文控件。**
- 页面总正文最多 10000 UTF-8 字节；每段最多 450 UTF-8 字节，顺序翻译，不自动截断超长正文。
- 暂不支持图片内文字、视频、外部网页、WKWebView 内容或尚未加载的正文。切换更新日志后要重新点「译」。不是整个 Sileo 汉化工具。
- 不处理购买凭据、账号和其他页面；不钩安装、购买或支付方法。

## 联网和隐私
使用第三方 MyMemory：`https://api.mymemory.translated.net/get`，英文→简体中文。首次翻译明确询问；不同意不发送文字，之后每次点击才发起。**正文文本和 IP 地址会发送给该服务，服务方可能保存/复用提交文本。请勿发送任何敏感内容。**长按「译」撤回同意；此操作不能删除服务方已有数据。

免费接口有按 IP 等计算的额度与可用性限制，无密钥、不保证稳定，也不绕过配额。错误/限额会原样转成提示，不伪装成已成功。使用临时 NSURLSession、系统 TLS 验证、不携带 Sileo cookie、拒绝跨域和非 HTTPS 重定向；不写入正文/译文磁盘缓存。缓存仅存在于当前阅读面板内存。不会自动调用 Apple 翻译、读取剪贴板或启动付费 API。

## 目标与安装
- 最低编译目标 iOS 15.0；运行保护上限 iOS 17.3.1。Apple 编译器分别生成真实 arm64 和 arm64e，再由 Theos 合并。
- 无根：`JiboSileoTranslate_0.1.0-beta2_rootless.deb`，包架构 iphoneos-arm64，路径 `/var/jb/Library/MobileSubstrate/DynamicLibraries/`。
- 隐根：`JiboSileoTranslate_0.1.0-beta2_roothide.deb`，包架构 iphoneos-arm64e，RootHide Theos 生成和链接 libroothide，不硬编码当前 .jbroot 名称。
- **仅能在已有兼容越狱/插件加载环境中使用。系统在范围内不代表该机型一定能越狱；TrollStore 单独存在也不等于能加载此 DEB。**不提供对 iOS 17.3.1 / 新机型越狱能力的承诺。没有 rootful 包。
- 目标 Bundle ID：`org.coolstar.SileoStore`。已静态核对本机 Sileo 2.5.1-15（iOS16.5）的类名/资源连接；不同 Sileo 分支/版本/魔改包需实测。如果找不到原生页面/按钮/正文，安全地不显示按钮或提示未找到，不猜测坐标。
- 选与你现有环境匹配的**一个** DEB，用包管理器安装，再完全关闭并重开 Sileo（不要由助手自动安装）。若无效果先确认 Sileo 是否允许加载插件。有冲突/闪退，使用其他包管理器或安全模式卸载 `com.jiboteng.sileotranslate`。不删除 Sileo 原数据。

## GitHub Actions
公开仓库：<https://github.com/xiaohuoche1/JiboSileoTranslate>

工作流 `build.yml` 用 `workflow_dispatch` 手动触发，macos-15，系统 Apple SDK，固定 RootHide Theos `8405d3154af9c452195823f3a486181af04819f2` 及子模块。

```sh
make clean package THEOS_PACKAGE_SCHEME=rootless THEOS_PACKAGE_DEBUG=0
make clean package THEOS_PACKAGE_SCHEME=roothide THEOS_PACKAGE_DEBUG=0
```

构建前运行真实 macOS Foundation 离线测试（Unicode 无损分段、响应解析、内存缓存、主线程一次回调、取消/替换请求），以及版本边界、UBSan 和源码隐私契约。测试用 NSURLProtocol 本地响应，不在 CI 发送详情文字。构建后 Apple codesign 严格验签两架构、检查部署版本/路径/权限和重包字节不变，输出 DEB/源码/日志/SHA256。

**编译/验签/离线测试不证明真机按钮布局、Swift 可访问性文本和网络在所有环境都可用。**暂未做设备矩阵、横竖屏/窄屏/动态字体和不同仓库详情/真实更新日志验证。机器翻译可能误译系统版本、警告或兼容性，必须核对原文。

## 首次源码提交传输
由于本地 shell 没有 GitHub token，首次通过 GitHub 工具上传校验和保护的压缩源码。Actions 校验 SHA256 后将其展开为可审查的正常源码提交，随后构建该提交；不执行传输包内脚本。后续直接使用正常源码。不会把本机 App 二进制、截图、密钥、cookies 或运行时信息上传到公开仓库。
