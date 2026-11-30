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

---

## 实测记录（commit 3d0df00，RTX 5060 Laptop 8G）

以下都是在这台机器上真发请求验证过的，不是照文档猜的。

### 生成是异步的

```
POST /sdcpp/v1/img_gen   → 202 {"id":"job_xxx","kind":"img_gen","poll_url":"/sdcpp/v1/jobs/job_xxx","status":"queued"}
GET  /sdcpp/v1/jobs/{id} → {"status":"generating|completed", "progress":{"stage":"sampling","completed":1,"total":2,...}, "result":{...}}
```

`POST /img_gen` **不会**直接返回图片。

### 请求体（实际接受的字段）

```json
{
  "prompt": "...", "negative_prompt": "",
  "clip_skip": -1, "width": 1024, "height": 1024, "seed": -1,
  "sample_params": {"sample_steps": 16, "guidance": {"txt_cfg": 1.0}},
  "lora": [{"path": "xxx.safetensors", "multiplier": 1.0, "is_high_noise": false}],
  "vae_tiling_params": {"enabled": false, "tile_size_w": 0, "tile_size_h": 0,
                        "target_overlap": 0.5, "rel_size_w": 0, "rel_size_h": 0},
  "cache_mode": "cache-dit", "cache_option": "threshold=0.25,warmup=4",
  "scm_mask": "", "scm_policy_dynamic": true,
  "output_format": "png", "output_compression": 100,
  "preview": "none", "preview_interval": 1,
  "batch_count": 1,
  "init_image": "data:image/png;base64,...", "strength": 0.75
}
```

踩过的坑：

- `cache` 嵌套写成 `{"cache": {"mode": ...}}` → **400 invalid generation parameters**；必须平铺成 `cache_mode` / `cache_option`
- `preview_mode` 是错的，字段名是 `preview`
- `shifted_timestep`、`guidance.slg` 是 DGL 专用，带上就 400（服务端 stderr：`sample.shifted_timestep: this parameter requires an explicit DGL workflow`）
- `lora` 传字符串数组会被拒，必须是对象数组
- 在请求里带 `"model": {...}` 指定模型会让当前 build 的 sd-server **卡死/退出**；改用命令行预载模型（`--diffusion-model/--llm/--t5xxl/--vae`）

### 结果字段

| 类型 | 取法 |
|---|---|
| 图片 | `result.images[].b64_json` |
| 视频 | `result.b64_json` + `result.mime_type`（`video/webm`）、`frame_count`、`fps` |

### img2img / LoRA / 视频

- img2img：`init_image` 传 data URL + `strength`，实测 202 接受并出图
- LoRA：`[{"path","multiplier","is_high_noise"}]`，实测 202 接受
- 视频：`POST /sdcpp/v1/vid_gen`，`video_frames` + `fps`，实测 9 帧 8fps 480×832，251.5 KB WebM，文件头 `1a 45 df a3` 合法

### DGL：接口能读、不能跑

- `GET /sdcpp/v1/dgl/scripts` → `{"directory":"dgl","scripts":["smoke.dgl"]}`
- `GET /sdcpp/v1/dgl/script?name=smoke.dgl` → 源码
- **`POST /sdcpp/v1/dgl/jobs` → 服务端进程直接消失**（三次复现，`{}`/`{"script":...}`/`{"source":...}` 都一样，连接被 reset，日志无任何报错）。用 `-M dgl` 启动 sd-server 也不成立（进程起不来）。
- 但 DGL 引擎本身是好的：`sd-cli -M dgl --script smoke.dgl` 能跑，14 秒出 512² 图（`image::save` 写盘 520 KB）。

所以 App 里 DGL 页做的是：列脚本、看源码、看内置函数表（`Resources/dgl-builtins.md`）、复制到电脑执行的命令。
