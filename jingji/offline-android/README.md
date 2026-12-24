# 经期一记 · Android 离线版

本目录的安装包使用系统 WebView 显示 `../preview`，不依赖网页服务器，也不申请网络权限。Flutter 工程单独保留。两种构建使用相同包名和本机记录格式。切换构建前请导出备份，避免卸载造成数据丢失。

## 本机构建

需要 JDK 17 或更新版本、Android 36 的 android.jar、AAPT2、Kotlin 2.3.20、AGP 9.3.1 中的 D8 和 apksig，以及原项目的本地 Android 调试签名。脚本默认查找本机 Gradle 缓存，也支持用环境变量指定路径。调试签名仅用于本机测试及覆盖安装。

在 jingji 目录运行以下命令。

```sh
node test/preview_dates.test.cjs
node test/journal_storage.test.cjs
ANDROID_JAR="$ANDROID_HOME/platforms/android-36/android.jar" bash offline-android/build.sh
```

产物位于 `build/offline/jingji-0.1.3.apk`。构建脚本校验签名、资源和压缩包，存在旧版 Flutter APK 时还会比对证书。使用更新的 Android System WebView。日历同步需用户授予日历权限，PDF 导出使用系统打印界面的“另存为 PDF”。

记录只在本地保存。默认记录本使用原应用的明文 v2 格式，恢复带密码的 v1 记录本后保持加密。网页版按站点独立存储，不与手机自动互传。
