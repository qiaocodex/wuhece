# 物盒册 · 个人物品资产与收纳空间管理

> 把家里的每件东西记清楚：物品、位置、价格、保修，完全离线的 Flutter 四端应用。

> 原项目名「归物」，因重名于 2026-11 更名为「物盒册」；包名（`guiwu`）、存储键（`guiwu.data.v2`）与备份标识作为兼容性内部标识保持不变。

物盒册由 Web 单页版重构而来，覆盖 Android / iOS / Web / Windows / macOS。数据默认只保存在本机，不上传服务器；需要多设备时，再自选 WebDAV、Supabase、S3 或自托管的 BoxBook Cloud。

## 为什么做这个？

家里的东西一多，找起来就靠回忆：明明记得放在某个盒子，翻遍柜子也找不到；买回来才发现已经有一个；保修过期了才想起来。物盒册要解决的就是这三件事——**东西在哪、有多少、值多少钱**。

几个设计取舍：

- **离线优先**：默认不联网、不注册，数据存在本机 `shared_preferences`，打开就能用。
- **格式开放**：JSON / CSV 随时导出导入，和 Web 版完全互通，不锁定在某个云服务里。
- **同步可选**：只有你自己配置 WebDAV / Supabase / S3 / BoxBook Cloud / 百度网盘后才会联网，不存在官方服务器。
- **四端一致**：手机、平板、桌面、浏览器共用一套数据模型与交互。

## 功能一览

### 物品与空间

- **物品库**：名称、分类、物品类型、数量、购入价格、购入渠道、购入日期、保修、配置、用处、存放位置、照片，一物一条记录；可按状态、分类、类型筛选，按价值、购入日期等排序。
- **待购**：想买但还没买的东西单独记一笔，不计入资产；买到后一键转为在用。
- **闲鱼转卖**：记录是否挂闲鱼、在售价格，卖出后登记出售日期与到账金额，自动算回收率。
- **空间管理**：按房间、柜子、盒子等收纳位置组织物品，找东西先找位置。
- **整理建议**：根据物品状态给出整理与处置建议。
- **标签与图片墙**：多标签管理，图片墙模式快速浏览。
- **数据分析**：分类与空间分布、处置统计、闲鱼转卖汇总、购入支出（本月 / 今年 / 累计）、月度资产曲线。
- **深色模式**：跟随系统或手动切换。

### 录入与 AI 助手

- **AI 对话录入**：一句话录入物品，例如「昨天买了个保温杯 99 块，放厨房」。
- **本地秒录快路径**：常见说法先在本地正则解析品名 / 价格 / 数量 / 日期 / 位置 / 保修，毫秒级完成；复杂句子才回退云端大模型。「想买个体脂秤 299」直接记为待购，「京东买了个保温杯 39.9」自动填上购入渠道。
- **录入成功卡片**：结构化回显名称、购入价格、数量、分类、类型、渠道、位置、购入日期，支持一键撤销或修改。
- **卖出 / 挂闲鱼**：对 AI 说「Kindle 卖了，500 块」，直接更新库里那一件，不会重复建档。

### 数据与同步

- **备份数据**：JSON / CSV 全量导出与导入，列别名兼容 Web 版；本地数据读不出来时先自动留存「恢复备份」、再载入示例数据，不会直接覆盖原数据。
- **导入物品表格**：支持 Excel（.xlsx）与 CSV，按「物品模板」的列名识别；多张工作表时可选择导入哪几张。
- **网盘 & 备份中心**（1.7.0）：WebDAV / Supabase / S3 / BoxBook Cloud 自托管 / 百度网盘。
- **历史版本快照**：每次云端上传或恢复前自动留存，本地保留 30 份（Web 端 3 份），可恢复到任意时点。
- **同步记录**：智能同步 / 上传 / 恢复 / 测试连接全部留痕，最多 100 条。
- **启动自动同步**：可选的开关，默认关闭；冲突不自动处理，只记入同步记录。

## 平台支持矩阵

| 能力 | Android | iOS | Web | Windows | macOS |
|---|---|---|---|---|---|
| 本地存储 | ✅ | ✅ | ✅ | ✅ | ✅ |
| 拍照 / 相册选图 | ✅ | ✅ | ✅（相册） | 文件选择 | 文件选择 |
| 图片压缩 | ✅ | ✅ | ✅ | ✅ | ✅ |
| 导出 JSON / CSV | 系统分享 | 系统分享 | 另存为下载 | 另存为对话框 | 另存为对话框 |
| 导入 JSON / CSV / Excel | ❌* | ✅ | ✅ | ✅ | ✅ |
| 云同步：WebDAV / Supabase / S3 / BoxBook Cloud | ✅ | ✅ | ✅ | ✅ | ✅ |
| 桌面快捷键 / 窗口尺寸记忆 | ✅ | — | — | ✅ | ✅ |
| 深色模式 / 标签管理 / 图片墙 | ✅ | ✅ | ✅ | ✅ | ✅ |
| 处置统计 / 月度资产曲线 | ✅ | ✅ | ✅ | ✅ | ✅ |
| 待购 / 闲鱼转卖 / 购入支出 | ✅ | ✅ | ✅ | ✅ | ✅ |

\* Android 的文件选择器依赖已经可用，但还没在真机上验证，导入入口暂时关闭（界面有提示）；手机端导入请先用 Web / 桌面端。

## 下载与安装

安装包在 [Releases](https://github.com/qiaocodex/wuhece/releases) 页面，当前最新为 **v1.8.0**：

| 平台 | 产物 | 安装方式 |
| --- | --- | --- |
| Android | `wuhece-v1.8.0-android.apk` | 直接安装（需允许安装未知来源应用） |
| Windows | `wuhece-v1.8.0-windows.zip` | 解压后运行 `guiwu.exe` |
| Web | `wuhece-v1.8.0-web.zip` | 解压后用任意静态 HTTP 服务托管 |
| iOS / macOS | 源码 | 分别用 Xcode / `flutter build macos` 构建，暂未进发布流水线 |

## 从源码运行

```bash
flutter pub get

flutter run -d windows        # Windows 桌面
flutter run -d chrome         # Web
flutter run                   # Android（设备 / 模拟器）

flutter test                  # 单元测试
flutter build web             # Web 发布包 → build/web
flutter build apk             # Android APK
flutter build windows         # Windows → build/windows/x64/runner/Release
```

> 国内环境已配置镜像：`PUB_HOSTED_URL=pub.flutter-io.cn`、`FLUTTER_STORAGE_BASE_URL=storage.flutter-io.cn`；
> Android Gradle Wrapper 已指向华为云镜像（`android/gradle/wrapper/gradle-wrapper.properties`）。

## 自托管同步服务（BoxBook Cloud）

`server/` 目录提供一套自托管同步服务端：多用户、共享物品册、Web 管理页、Docker 一键部署，Notion 式地把数据放在你自己的机器上。启动方式、环境变量和接口说明见 [server/README.md](server/README.md)。

## 项目结构

```text
lib/
├── main.dart                  # 入口：持久化初始化、发布包异常可视化
├── app.dart                   # MaterialApp、中文本地化、主题
├── models/models.dart         # Item / Space / Category / AppSettings
│                              #   字段与 Web 版 guiwu.data.v2 JSON Schema 一致
├── store/
│   ├── app_store.dart         # ChangeNotifier：增删改查 + 统计 + 整理建议引擎
│   ├── recovery_store.dart    # 恢复备份：本地数据读不出来时原样留存的原始数据
│   └── seed_data.dart         # 示例数据（与 Web 版一致）
├── services/
│   ├── image_service.dart     # 选图 + 统一压缩管线（≤900px JPEG72 → dataURL）
│   ├── file_io.dart           # 导入导出平台适配（条件导出：native / web）
│   ├── csv.dart               # CSV / Excel 共用的列别名、导入映射与导出（兼容 Web 版列名）
│   ├── xlsx_reader.dart       # Excel（.xlsx）只读解析：工作表 → 表头 + 行
│   ├── item_import.dart       # 表格导入：定位物品表、选表、生成物品
│   ├── glm_chat.dart          # AI 助手（智谱 GLM，function calling 调用本地录入）
│   ├── quick_entry.dart       # 本地秒录快路径 + 快路径 / AI 共用的落库函数
│   ├── sync/                  # WebDAV / Supabase / S3 / BoxBook / 百度网盘后端
│   └── dates.dart / format.dart / id.dart
└── ui/
    ├── theme.dart             # 暖纸色设计系统（#F5F2ED / #2E6B5E）
    ├── widgets.dart           # 卡片 / 环形图 / 进度条 / 徽章 / 响应式弹层
    ├── shell.dart             # 自适应外壳：宽屏侧栏 ↔ 窄屏底部导航
    └── pages/                 # 总览 / 物品库 / 空间 / 整理建议 / 数据分析 / 设置
server/                        # BoxBook Cloud 自托管同步服务端（Docker）
test/                          # 单元 / 组件测试
```

**状态管理**：零第三方依赖，`AppStore extends ChangeNotifier` + `ListenableBuilder`。

**持久化**：`shared_preferences`（键 `guiwu.data.v2`），JSON 结构与 Web 版完全一致——Web 版导出的 JSON 备份可直接导入本应用，反之亦然。
本地数据解析失败时，原始内容会先原样留存为恢复备份（键 `guiwu.data.recovery`），备份写成功后示例数据才落盘。

## 常见问题

| 现象 | 原因 / 解决 |
| --- | --- |
| Android 上找不到导入入口 | Android 的文件选择器还没在真机上验证，导入入口暂时关闭；请用 Web / 桌面端导入，手机端仅支持导出分享 |
| 导入 Excel 时提示没有物品表 | 工作表第一列区域需要有「物品名称」表头和至少一行数据；「订阅产品表」这类不叫「物品名称」的表不会被当成物品表 |
| Web 版打开同步后的数据，「待购」显示成「在用」 | 旧版 Web 版不认识「待购」状态，数据不会丢失；回到 App 里显示正常 |
| 百度网盘同步提示未授权 | 百度禁止共享开发者账号，需在 [百度网盘开放平台](https://pan.baidu.com/union) 自备 AppKey / SecretKey，再用设备码登录 |
| 云端同步失败 | 先在设置里点「测试连接」；检查地址、账号、应用密码（坚果云要用应用密码而非登录密码） |
| 换手机后数据没了 | 数据默认只存本机。换机前请用「备份数据」导出 JSON / CSV，或提前配置云同步 |
| 启动时提示「本地数据读取失败」 | 本地数据解析失败，应用临时显示示例数据；原数据已原样留存为「恢复备份」，到「设置 → 网盘 & 备份 → 备份数据」导出保存，排查原因后再导入恢复 |
| Web 版和原生版数据能互通吗 | 可以。导出的 JSON 结构一致，双向导入即可 |
| Web 端 localStorage 数据怎么迁移 | 在 Web 版导出 JSON，再到目标端导入；一键迁移引导仍在计划中 |
| iOS / macOS 没有现成安装包 | 发布流水线暂只构建 Android / Web / Windows，iOS / macOS 需本地源码构建 |

## 后续计划

- [ ] Android / iOS 真机全面回归
- [ ] iOS / macOS 签名配置，macOS Release 产物接入流水线
- [ ] Web 版 localStorage 数据一键迁移引导
- [ ] 中英文国际化

## 隐私

- 数据完全离线保存在本机，不上传服务器。
- 不内置统计 SDK、广告 SDK 或遥测。
- 只有在主动配置云同步、使用 AI 助手或导入导出时才涉及网络。
