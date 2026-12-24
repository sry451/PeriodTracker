# 经期一记 · PWA

在独立的 PWA 分支构建网页版。原安卓工程和 APK 打包脚本不依赖此构建。构建仅复制指定的前端文件及两个图标，不发布仓库根目录、测试、个人记录或密钥。

## 下载与安装

[手机下载引导页](https://periodtracker-6c2.pages.dev/download/) · [分享二维码](https://periodtracker-6c2.pages.dev/download/qr.png)

构建时从本地打包目录或固定版本的 GitHub Release 获取 APK，并核对 SHA-256。用户直接从 Pages 下载，无需访问 GitHub。新 APK 发布后同步更新 `pwa/download.mjs` 的版本与校验值。独立目录 `dist/download/` 可单独托管，iPhone 入口和二维码仍指向正式站点。

## 使用

iPhone 在 Safari 中打开正式 HTTPS 地址，轻点分享 → 添加到主屏幕 → 作为网页 App 打开。首次联网启动，待缓存完成后可离线使用。浏览器与主屏幕 App 的数据可能分开，建议先安装再导入。更新后关闭所有旧窗口，再联网打开。

Android 可直接安装浏览器提供的 PWA，无需未知来源权限。另行安装 APK 时，若系统提示“允许安装未知来源应用”，请先确认来源可信，只给打开 APK 的浏览器或文件管理器临时授权，安装后关闭。来源不明请取消。

本机数据存放在 IndexedDB，默认不上传。设置 → 数据保护与备份可启用密码，密码无法重置。系统清理网页数据、卸载或更换设备都可能丢失记录。至少每月导出备份并妥善保存。TXT 为明文。

## 部署

使用 Node 22.19 或更高版本。仓库根目录运行 `sh pwa/check.sh` 和 `node pwa/test.mjs`。本地静态预览可用 `python3 -m http.server 8767 --directory dist --bind 127.0.0.1`，在线服务需要 Cloudflare 绑定。

正式地址为 [经期一记](https://periodtracker-6c2.pages.dev)。当前使用 Cloudflare Pages Direct Upload，项目名 periodtracker，生产分支 PWA。原生 Git 集成未启用。D1 数据库 periodtracker 在生产环境绑定为 DB，表结构见 pwa/schema.sql。请勿在预览环境绑定生产数据库。

### 更新

- 本机已登录 Wrangler 时，在仓库根目录运行下列命令发布网页与 Pages Functions。

```sh
sh pwa/check.sh && node pwa/test.mjs &&
npx wrangler@4.177.0 pages deploy dist --project-name periodtracker --branch PWA
```

- GitHub Actions 自动部署使用仓库变量 CLOUDFLARE_ACCOUNT_ID 和 Actions 密钥 CLOUDFLARE_API_TOKEN。令牌仅需此账户的 Cloudflare Pages 编辑权限。请勿将令牌提交到仓库。配置完成后可在 Actions → Publish PWA → Run workflow 手动验证。后续每次推送到 PWA 分支都会自动测试、构建并发布网页和 Pages Functions。仅使用免费额度，请勿开启付费超额使用。
- 定时 Worker periodtracker-reminders 每五分钟检查通知队列，无对外 HTTP 入口。修改调度逻辑后需要单独部署，避免向自动部署令牌授予 Workers 管理权限。运行 `node pwa/worker-config.mjs <D1数据库ID> https://periodtracker-6c2.pages.dev` 生成不入库的配置，再运行 `npx wrangler@4.177.0 deploy --config pwa/worker.local.json`。

## 隐私与在线服务

- 日历订阅在用户选择后上传未来六个月预计首日时间，链接持有者能读取日期。只给本人的系统日历使用，勿转发。日历刷新和提醒受系统控制。关闭订阅后还需从系统日历移除订阅。
- iOS 16.4 及以上主屏幕 App 可以授权 Web Push。仅上传推送端点和提醒时间。服务按设备生成时间时的时区排程，每五分钟检查一次，通知不含经期明细。修改记录后联网同步，离线修改需再次联网打开。长期不打开不会无限外推。日历和通知记录在最后更新 210 天后过期。
- 仅在手动选择后上传密码加密的快照，365 天后过期。恢复码是访问凭据，请与密码分开保管。恢复到其他设备后请重新设置在线提醒。删除本机数据前先关闭在线功能。服务使用 Cloudflare D1，提供商的数据库恢复历史可能在删除后暂时保留。不要在日志、截图中公开订阅网址、恢复码或推送端点。
- 此版本供小范围使用，API 无用户注册，凭随机生成的私密凭证访问。不要公开推广，避免免费配额被滥用。
