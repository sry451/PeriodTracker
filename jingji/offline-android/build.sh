#!/usr/bin/env bash
# Offline build using the Android Gradle plugin and Kotlin distribution in Gradle's cache.
set -euo pipefail
cd "$(dirname "$0")"
gradle="${GRADLE_USER_HOME:-$HOME/.gradle}"
cache="$gradle/caches/modules-2/files-2.1/com.android.tools.build"
api="${ANDROID_JAR:-${ANDROID_HOME:-}/platforms/android-36/android.jar}"
aapt="${AAPT2:-$(find "$gradle/caches" -path '*/aapt2-9.3.1-*/aapt2' -type f -print -quit)}"
klib="${KOTLIN_LIB:-$(dirname "$(find "$gradle/wrapper/dists" -name kotlin-stdlib-2.3.20.jar -print -quit)")}"
d8="${D8_JAR:-$(find "$cache/builder/9.3.1" -name 'builder-*.jar' -print -quit)}"
sig="${APKSIG_JAR:-$(find "$cache/apksig/9.3.1" -name 'apksig-*.jar' -print -quit)}"
key="${DEBUG_KEYSTORE:-$HOME/.android/debug.keystore}"
for dep in "$api" "$aapt" "$klib/kotlin-stdlib-2.3.20.jar" "$d8" "$sig" "$key"; do
  if [[ ! -f "$dep" ]]; then echo "Missing build dependency $dep" >&2; exit 1; fi
done
src=../android/app/src/main
out=../build/offline
mkdir -p "$out"
work=$(mktemp -d "$out/build.XXXXXX")
mkdir -p "$work"/{res,assets,classes,dex}
cp -R "$src"/res/mipmap-* "$work/res/"
cp ../preview/{index.html,dates.js,storage.js,motion.css} "$work/assets/"
"$aapt" compile --dir "$work/res" -o "$work/resources.zip"
"$aapt" link -I "$api" --manifest AndroidManifest.xml -A "$work/assets" --java "$work/gen" -o "$work/unsigned.apk" "$work/resources.zip"
javac --release 17 -d "$work/classes" "$work"/gen/cn/jingji/jingji/R.java
stdlib="$klib/kotlin-stdlib-2.3.20.jar"
java --enable-native-access=ALL-UNNAMED -cp "$klib/*" org.jetbrains.kotlin.cli.jvm.K2JVMCompiler \
  -no-stdlib -no-reflect -jvm-target 17 -classpath "$api:$stdlib:$work/classes" \
  -d "$work/classes" MainActivity.kt "$src"/kotlin/cn/jingji/jingji/{PeriodCalendar,ReminderReceiver}.kt
jar cf "$work/app.jar" -C "$work/classes" .
java -cp "$d8" com.android.tools.r8.D8 --release --min-api 24 --lib "$api" --output "$work/dex" "$work/app.jar" "$stdlib"
(cd "$work/dex" && zip -q -X ../unsigned.apk classes*.dex)
apk="$out/jingji-0.1.3.apk"
java -cp "$sig" Sign.java "$key" "$work/unsigned.apk" "$apk" ../build/app/outputs/flutter-apk/app-release.apk
"$aapt" dump badging "$apk" > "$work/badging"
head -n 14 "$work/badging"
unzip -tq "$apk"
for f in index.html dates.js storage.js motion.css; do
  unzip -p "$apk" "assets/$f" | cmp - "../preview/$f"
done
shasum -a 256 "$apk"
