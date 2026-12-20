# 季伯 sileo 翻译 · 0.1.0-beta6

实验版本：beta6 主打**完全免费、开箱即用**——免密钥的必应通道作为默认主力，不填任何密钥也能翻译；百度/OpenAI 兼容接口是可选加速项，MyMemory 仅兜底。尚未在目标设备安装、注入或实测；iOS 15.0–17.3.1 / 全系列机型是适配目标，不是已验证兼容性声明。

## 为什么 beta3 翻不出来

beta3 依赖四个无密钥公共接口，实测（中国大陆网络）全部不可用：

| 服务 | 实测结果 |
|---|---|
| MyMemory | 可连通，但按出口 IP 限流，返回 `429 / MYMEMORY WARNING`（额度已用尽） |
| Google Translate 公共接口 | 连接被重置，`translate.googleapis.com` 503 |
| LibreTranslate（astian） | 域名无法建立连接 |
| LibreTranslate（德国实例） | Cloudflare 403 |

因此 beta3 的「按顺序回退」必然全部失败，这与插件本身逻辑无关，是公共接口在国内不再可用。

## 翻译服务（固定顺序）

1. **百度翻译开放平台**（需密钥）：在 fanyi-api.baidu.com 开通「通用文本翻译」，填 AppID + 密钥。国内直连、有免费字符额度，签名 `MD5(appid + q + salt + key)`；标准版 1 QPS，同一页多段时引擎会自动间隔 1.05 秒。
2. **OpenAI 兼容接口**（需密钥）：自填 `https://…/v1` 地址、密钥、模型，默认 `https://api.deepseek.com/v1` + `deepseek-chat`。只接受 https，密钥走 `Authorization: Bearer`，不写进网址。
3. **必应翻译**（免密钥）：与网页版同一接口。先用浏览器 UA 取 `cn.bing.com/translator` 页面里的 `IG` 与 `params_AbusePreventionHelper` 令牌（缓存 30 分钟），再 POST `ttranslatev3` 取译文；令牌中途失效（statusCode 205）会重新取一次。实测北京出口可直连。
4. **MyMemory 公共接口**：无需配置，按 IP 每日限额，仅作兜底。

某个服务失败时才尝试下一个；**没有填写密钥的服务会直接跳过，不会被计为“已尝试”**。填好密钥并保存后，设置页会自动打开对应开关。不填任何密钥时，必应通道即可直接工作；必应也被关掉时，面板会提示去设置里填写密钥，不会发出无意义的请求。

## 阅读行为

- 在 Sileo 原生详情页价格/获取按钮左侧插入 40pt「译」按钮。
- 点击后读取当前已加载的原生详情或更新日志，打开独立中文阅读面板。
- 面板可切换中文/原文、复制文字、取消和重试；不会改动购买、安装、账号或支付。
- 正文最多 10000 UTF-8 字节。分段按服务上限自适应：MyMemory 450、必应 900、百度/OpenAI 1800 UTF-8 字节，尽量在空白处断开，减少请求次数（免费接口最怕的就是请求太多）。
- 网络瞬断会静默重发一次；必应页面令牌失效（statusCode 205）会重新取一次令牌。
- 不支持图片文字、视频、外部网页或尚未加载的正文。
- 翻译结果是机器翻译，系统版本和兼容说明必须核对原文。

## 隐私

首次使用会明确询问联网同意。只有实际被尝试的接口会收到正文和你的 IP；AppID / 密钥只保存在本机偏好文件（`/var/mobile/Library/Preferences/com.jiboteng.sileotranslate.controls.plist`），仅随请求发送给对应服务，不写日志、不上传第三方。服务方可能保存或复用提交文本，请勿发送敏感内容。修改任意密钥或开关都会使当前阅读面板失效并要求重新同意；长按「译」可撤回所有同意。设置页不联网，不读取 Sileo 账号、购买凭据或付款数据。

插件使用临时 NSURLSession、系统 TLS 验证、不携带 Sileo Cookie，只允许同主机 HTTPS 重定向；正文和译文不写入磁盘，缓存只存在当前阅读面板内存。

## 安装目标

- 无根（Dopamine）：`JiboSileoTranslate-0.1.0-beta6-test-rootless.deb`，iphoneos-arm64。
- 隐根（RootHide）：`JiboSileoTranslate-0.1.0-beta6-test-roothide.deb`，iphoneos-arm64e。
- 目标 Bundle ID：`org.coolstar.SileoStore`；依赖 PreferenceLoader 和可加载 tweak 的越狱环境。
- 两个包只能按现有环境选择一个。安装后请完全退出并重新打开 Sileo。
- 如遇冲突或闪退，进入安全模式卸载 `com.jiboteng.sileotranslate`。本项目不提供越狱能力，也没有 rootful 包。

## 构建与验证

公开仓库：<https://github.com/xiaohuoche1/JiboSileoTranslate>

```sh
make clean package THEOS_PACKAGE_SCHEME=rootless THEOS_PACKAGE_DEBUG=0
make clean package THEOS_PACKAGE_SCHEME=roothide THEOS_PACKAGE_DEBUG=0
```

GitHub Actions 使用 macos-15-intel、Apple SDK 和固定 RootHide Theos。构建前执行 Python 静态契约（beta6）、Foundation 离线设置测试、Unicode 分段/百度签名/必应令牌与响应解析/回退/取消测试及 UBSan；构建后执行 Apple strict 签名、双架构、部署版本、设置资源、路径和重包字节校验。离线测试不等于真机 UI、不同 Sileo 版本或实际网络可用性证明。
