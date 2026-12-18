# 季伯 sileo 翻译 · 0.1.0-beta3

实验版本：beta3 增加多个可切换翻译服务及失败自动回退。尚未在目标设备安装、注入或实测；iOS 15.0–17.3.1 / 全系列机型是适配目标，不是已验证兼容性声明。

## 设置中的翻译服务
在「设置 → 季伯 sileo 翻译」中可以分别开启或关闭：

1. MyMemory
2. Google Translate 公共接口
3. LibreTranslate astian 公共实例
4. LibreTranslate 德国公共实例

正文按以上固定顺序尝试已开启服务。当前服务遇到限流、额度耗尽、超时、网络错误或响应异常时，才尝试下一个；同一次阅读任务中已经失败的服务会暂时跳过。关闭全部服务时不会发起网络请求。

这些都是无 API 密钥的公共接口，不保证长期可用，可能受到网络环境、服务端额度、限流、接口变更或服务停止影响。设置页可以逐个关闭不稳定的实例。

## 阅读行为
- 在 Sileo 原生详情页价格/获取按钮左侧插入 40pt「译」按钮。
- 点击后读取当前已加载的原生详情或更新日志，打开独立中文阅读面板。
- 面板可切换中文/原文、复制文字、取消和重试；不会改动购买、安装、账号或支付。
- 正文最多 10000 UTF-8 字节，每段最多 450 UTF-8 字节；不支持图片文字、视频、外部网页或尚未加载的正文。
- 翻译结果是机器翻译，系统版本和兼容说明必须核对原文。

## 隐私
首次使用会明确询问联网同意。实际被尝试的第三方服务会收到当前正文和你的 IP 地址，服务方可能保存或复用文本，请勿发送敏感内容。旧 beta2 的 MyMemory 同意不会自动扩展到 beta3 新服务；长按「译」可撤回 beta3 的所有服务同意，下次重新询问。设置页不联网，不读取 Sileo 账号、购买凭据或付款数据。

插件使用临时 NSURLSession、系统 TLS 验证、不携带 Sileo Cookie，只允许固定 HTTPS 主机的重定向；正文和译文不写入磁盘，缓存只存在当前阅读面板内存。

## 安装目标
- 无根包：`JiboSileoTranslate_0.1.0-beta3_rootless.deb`，架构 iphoneos-arm64。
- RootHide 包：`JiboSileoTranslate_0.1.0-beta3_roothide.deb`，架构 iphoneos-arm64e。
- 目标 Bundle ID：`org.coolstar.SileoStore`；依赖 PreferenceLoader 和可加载 tweak 的越狱环境。
- 两个包只能按现有环境选择一个。安装后请完全退出并重新打开 Sileo。
- 若无效果，请先确认插件加载器和 Sileo 版本；不同 Sileo 分支需实测。
- 如遇冲突或闪退，进入安全模式卸载 `com.jiboteng.sileotranslate`。本项目不提供越狱能力，也没有 rootful 包。

## 构建与验证
公开仓库：<https://github.com/xiaohuoche1/JiboSileoTranslate>

```sh
make clean package THEOS_PACKAGE_SCHEME=rootless THEOS_PACKAGE_DEBUG=0
make clean package THEOS_PACKAGE_SCHEME=roothide THEOS_PACKAGE_DEBUG=0
```

GitHub Actions 使用 macos-15-intel、Apple SDK 和固定 RootHide Theos。构建前执行 Python 静态契约、Foundation 离线设置测试、Unicode 分段/响应解析/回退/取消测试及 UBSan；构建后执行 Apple strict 签名、双架构、部署版本、设置资源、路径和重包字节校验。离线测试不等于真机 UI、不同 Sileo 版本或实际网络可用性证明。
