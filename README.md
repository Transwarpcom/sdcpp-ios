# SDCppRemote

给 [stable-diffusion.cpp](https://github.com/leejet/stable-diffusion.cpp) 的 `sd-server` 用的 iOS 客户端。

后端地址和 API Key **全部手动填写、存在本机**：地址进 `UserDefaults`，Key 进系统钥匙串（Keychain）。没有内置服务器、没有默认 Key、不上传任何数据。

## 功能

- 设置页填 `Base URL` + `API Key`，点「保存」立即持久化；重启 App、杀进程后仍在
- 「测试连接」直接打 `/sdcpp/v1/models/status`，能看到服务器状态和已加载的模型
- 生成页：提示词、步数、宽高、种子，点「生成」后**实时显示已用秒数**
- 结果图可一键存进相册
- 生成接口响应格式不统一，客户端按「images[] / image / data / job_id 轮询」四种情况兼容

## 构建

没有 Mac 也能拿到 IPA：仓库里带 GitHub Actions 工作流，push 后自动出一个**未签名 IPA**（Artifact 里下载 `SDCppRemote-unsigned-ipa`）。

本机构建（需要 Xcode 15+ 和 [XcodeGen](https://github.com/yonaskolb/XcodeGen)）：

```bash
brew install xcodegen
xcodegen generate
open SDCppRemote.xcodeproj    # 选自己的 Team 直接跑真机
```

## 安装未签名 IPA

未签名 IPA 需要自己签：

- **TrollStore**（iOS 14–16.6.1 / 17.0）：直接装
- **AltStore / SideStore / Sideloadly**：用 Apple ID 免费签名，7 天有效
- **企业证书**：自己有就签

## 接口约定

默认走 `sd-server` 的 `/sdcpp/v1/*`：

| 用途 | 方法 | 路径 |
|---|---|---|
| 服务器/模型状态 | GET | `/sdcpp/v1/models/status` |
| 生成 | POST | `/sdcpp/v1/img_gen` |
| 任务轮询 | GET | `/sdcpp/v1/jobs/{id}` |

请求头带 `Authorization: Bearer <API Key>`。

生成请求体：

```json
{
  "prompt": "...",
  "negative_prompt": "",
  "steps": 16,
  "cfg_scale": 1.0,
  "width": 1024,
  "height": 1024,
  "seed": -1,
  "sampling_method": "euler",
  "n": 1
}
```

如果你的 `sd-server` 版本字段名不同，只需要改 `Sources/SDClient.swift` 里的 `payload` 和 `extractImage`，UI 不用动。

## 注意

- App 里开了 `NSAllowsArbitraryLoads`，因为自建后端常见 http；正式发布到 App Store 前应当改成只允许 https 域名。
- 不要在截图、issue 里贴出你的 API Key。

## 许可

MIT
