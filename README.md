# AnnaShelf

安娜的档案（Anna's Archive）iOS 客户端。搜索、看详情、排队下载电子书，界面是深色液态玻璃质感，触感走 CoreHaptics。

> 只做客户端，不含任何书籍内容；下载的是站点本身提供的链接，能不能下取决于站点与你的账号权限。

## 功能

- 三镜像切换（`.gl` / `.gd` / `.pk`），自动探测可达性
- 搜索：关键词 + 格式 / 语言 / 排序筛选，滚动到底自动翻页
- 详情：封面、作者、出版社、年份、语言、页数、ISBN、MD5、简介
- 下载：填会员密钥走 `/dyn/api/fast_download.json` 直链；没密钥退回 `/slow_download/` 免费线路
- 下载队列：进度、取消、后台保活、完成进度条推进「文件」App 的 Books 文件夹
- 人机校验：被 DDoS-Guard 拦下时用内置 WebView 过盾，cookie 自动回灌给 URLSession

## 界面

- 手写「液态玻璃」：`ultraThinMaterial` / `thickMaterial` + 双层斜向折射高光 + 四段镜面描边 + 内阴影 + 外投影（不依赖 iOS 26 的 `glassEffect`，iOS 16 也有同样观感）
- 底栏是悬浮玻璃胶囊，选中位用 `matchedGeometryEffect` 滑动
- 三个页面常驻，切页零重建，搜索结果和滚动位置都不会丢

## 触感（CoreHaptics）

`HapticEngine` 用 `CHHapticEngine` 编真实波形，硬件不支持时回落 `UIImpactFeedbackGenerator`：

| 事件 | 手感 |
| --- | --- |
| `tap` | 极轻的单点，用于列表点按 |
| `select` | 更钝的换挡感，用于切 tab / 切换筛选项 |
| `toggle` | 双击式两段，用于开关 |
| `pop` | 强瞬态 + 余震，用于重要动作 |
| `success` / `warning` / `error` | 上行三连 / 两段警告 / 下行三连 |
| `sweep` | 连续微振，55ms 节流，用于滚动掠过 |

## 构建

仓库自带 GitHub Actions：推 `main` 就编，产物是未签名 IPA，同时挂到 Release。

```bash
xcodegen generate
xcodebuild -project AnnaShelf.xcodeproj -target AnnaShelf -configuration Release \
  -sdk iphoneos -derivedDataPath build ARCHS=arm64 \
  CODE_SIGNING_ALLOWED=NO build
```

产物在 `build/Build/Products/Release-iphoneos/AnnaShelf.app`，打成 `Payload/` 后 zip 改名 `.ipa`。

安装需要自签（Sideloadly / AltStore）或 TrollStore，系统要求 iOS 16.0+。

## 结构

```
Sources/
  App.swift            应用入口、AppState、根视图与玻璃 tab 栏
  SearchView.swift     搜索页、筛选面板、结果行
  DetailView.swift     详情页与下载发起
  DownloadsView.swift  下载队列
  SettingsView.swift   镜像 / 密钥 / 过盾 / 存储
  ChallengeView.swift  WKWebView 过盾并回收 cookie
  AnnasClient.swift    HTTP 客户端与 HTML 解析
  CookieJar.swift      cookie 存储与注入
  DownloadManager.swift URLSession 下载与进度
  HTML.swift           正则 + 文本窗口容错解析
  Models.swift         数据模型
  Theme.swift          配色 / 玻璃 / 触感 / 动效
```

## 说明

站点的 HTML 结构可能随时变，解析层是按「md5 锚点 + 文本窗口」写的，字段缺失时只会少显示而不会崩。抓的是服务端渲染页，没有公开 API。
