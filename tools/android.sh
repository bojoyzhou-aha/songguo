#!/usr/bin/env bash
# Keep Gradle and the AVD in this checkout. No host-wide SDK configuration.
set -euo pipefail
cd "$(dirname "$0")/.."
cache="$PWD/.cache"
export PATH="$cache/flutter/bin:$cache/bin:$HOME/.cargo/bin:$PATH"
if [[ -x "$cache/flutter/bin/flutter" ]]; then export PUB_CACHE="$cache/pub"; fi
if [[ -d "$cache/rustup/toolchains/1.100.0-x86_64-unknown-linux-gnu" ]]; then
  export RUSTUP_HOME="$cache/rustup" RUSTUP_TOOLCHAIN=1.100.0
fi
if [[ -x "$cache/android-sdk/cmdline-tools/latest/bin/sdkmanager" ]]; then
  export ANDROID_HOME="$cache/android-sdk"
fi
export ANDROID_HOME="${ANDROID_HOME:-$cache/android-sdk}"
export ANDROID_SDK_ROOT="$ANDROID_HOME"
export ANDROID_AVD_HOME="$cache/avds" ANDROID_USER_HOME="$cache/android-user"
export GRADLE_USER_HOME="$cache/gradle"
if [[ -x /usr/lib/jvm/java-21-openjdk/bin/java && -d "$cache/android-sdk" ]]; then
  export JAVA_HOME=/usr/lib/jvm/java-21-openjdk
fi
export PATH="${JAVA_HOME:+$JAVA_HOME/bin:}$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$PATH"
# Java ignores HTTPS_PROXY by default. Never place user/password data in JVM options.
if [[ -n "${HTTPS_PROXY:-}" && "${JAVA_TOOL_OPTIONS:-}" != *proxyHost* ]]; then
  proxy_args="$(python3 -B -c 'import os,urllib.parse
p=urllib.parse.urlparse(os.environ["HTTPS_PROXY"])
if p.scheme=="http" and p.hostname and p.port and not p.username and not p.password:
 print(" ".join(f"-D{s}.proxyHost={p.hostname} -D{s}.proxyPort={p.port}" for s in ("http","https")))')"
  if [[ -n "$proxy_args" ]]; then
    export JAVA_TOOL_OPTIONS="${JAVA_TOOL_OPTIONS:-} $proxy_args -Dhttp.nonProxyHosts=localhost|127.*"
    if [[ -f /etc/pki/java/cacerts && "$JAVA_TOOL_OPTIONS" != *trustStore* ]]; then
      export JAVA_TOOL_OPTIONS="$JAVA_TOOL_OPTIONS -Djavax.net.ssl.trustStore=/etc/pki/java/cacerts"
    fi
  fi
fi
export GRADLE_OPTS="${GRADLE_OPTS:-} -Dorg.gradle.workers.max=6"
device=pixel_5
port=5554
if [[ ${TV:-0} == 1 ]]; then
  [[ ${API:-36} == 36 ]] || { echo '电视镜像使用 API 36'; exit 2; }
  image='system-images;android-36;android-tv;x86_64'
  avd=sgtv36
  device=tv_1080p
  port=5556
else
  case "${API:-35}" in
    28) image='system-images;android-28;google_apis;x86_64'; avd=sg28 ;;
    35) image='system-images;android-35;default;x86_64'; avd=sg35 ;;
    37)
      case "${IMAGE37:-37.0}" in
        37.0) image='system-images;android-37.0;default;x86_64'; avd=sg37 ;;
        37.2) image='system-images;android-37.2;default;x86_64'; avd=sg372; port=5558 ;;
        *) echo 'API 37 镜像支持 IMAGE37=37.0 或 37.2'; exit 2 ;;
      esac
      ;;
    *) echo '手机支持 API=28、35 或 37'; exit 2 ;;
  esac
fi
case "${1:-}" in
  setup)
    mkdir -p "$ANDROID_AVD_HOME" "$ANDROID_USER_HOME"
    if ! command -v sdkmanager >/dev/null; then
      [[ "$(uname -sm)" == 'Linux x86_64' && "$ANDROID_HOME" == "$cache/android-sdk" ]] || {
        echo '请先用 Android Studio 安装 Command-line Tools 并设置 ANDROID_HOME'; exit 2; }
      mkdir -p "$ANDROID_HOME/cmdline-tools"
      curl -fLSs --retry 3 https://dl.google.com/android/repository/commandlinetools-linux-13114758_latest.zip -o "$cache/cli19.zip"
      echo "5fdcc763663eefb86a5b8879697aa6088b041e70  $cache/cli19.zip" | sha1sum -c
      unzip -q "$cache/cli19.zip" -d "$cache"
      mv "$cache/cmdline-tools" "$ANDROID_HOME/cmdline-tools/latest"
    fi
    # Plugins still compile against 36. The app uses API 37 (SDK package 37.0).
    sdkmanager --sdk_root="$ANDROID_HOME" --install platform-tools \
      'platforms;android-36' 'build-tools;36.0.0' 'platforms;android-37.0' 'build-tools;37.0.0' \
      'ndk;28.2.13676358' 'cmake;3.22.1' emulator "$image"
    rustup target add --toolchain 1.100.0 x86_64-linux-android aarch64-linux-android armv7-linux-androideabi
    if [[ ! -e "$ANDROID_AVD_HOME/$avd.ini" ]]; then
      echo no | avdmanager create avd -p "$ANDROID_AVD_HOME/$avd.avd" -n "$avd" -k "$image" -d "$device" --abi x86_64
    fi
    ;;
  build)
    flutter build apk --debug --no-pub --target-platform "${SG_ANDROID_TARGETS:-android-arm,android-arm64,android-x64}"
    ;;
  verify)
    apk=build/app/outputs/flutter-apk/app-debug.apk
    bt="$ANDROID_HOME/build-tools/37.0.0"
    [[ -f "$apk" ]] || { echo '请先运行 make apk'; exit 2; }
    metadata="$("$bt/aapt" dump badging "$apk")"
    grep -F "compileSdkVersion='37'" <<<"$metadata"
    grep -Fx "sdkVersion:'28'" <<<"$metadata"
    grep -Fx "targetSdkVersion:'37'" <<<"$metadata"
    javap -verbose build/app/tmp/kotlin-classes/debug/dev/songguo/songguo/MainActivity.class | grep -F 'major version: 61'
    "$bt/apksigner" verify --verbose "$apk" | grep -F 'Verified using v2 scheme (APK Signature Scheme v2): true'
    "$bt/zipalign" -c -P 16 4 "$apk"
    echo 'Android SDK、JVM 字节码、调试签名和 APK 对齐检查通过'
    ;;
  emulator)
    [[ -f "$ANDROID_AVD_HOME/$avd.ini" ]] || { echo "未创建 $avd，请先运行 make android-setup，电视加 TV=1"; exit 2; }
    adb start-server
    args=(-avd "$avd" -port "$port" -no-window -no-audio -no-boot-anim -no-snapshot -gpu swiftshader -memory 3072 -cores 4 -no-metrics)
    if [[ -w /dev/kvm || ${TEMP_KVM:-0} != 1 ]]; then
      emulator -accel-check
      exec emulator "${args[@]}"
    fi
    # Explicit, transient access on Linux hosts with an otherwise root-only device.
    [[ -c /dev/kvm && "$(stat -c '%u:%a' /dev/kvm)" == "0:600" ]]
    [[ "$(getfacl -cp /dev/kvm | sed '/^$/d')" == $'user::rw-\ngroup::---\nother::---' ]]
    uid=$(id -u)
    restore_kvm() { sudo -n setfacl -x "u:$uid,m" /dev/kvm; }
    sudo -n setfacl -m "u:$uid:rw" /dev/kvm
    trap restore_kvm EXIT
    emulator "${args[@]}" &
    pid=$!
    for _ in {1..55}; do
      kill -0 "$pid"
      if [[ "$(adb -s "emulator-$port" get-state 2>/dev/null || true)" == device ]]; then break; fi
      sleep 1
    done
    restore_kvm
    trap - EXIT
    wait "$pid"
    exit 0
    ;;
  stop)
    [[ "$(adb -s "emulator-$port" emu avd name | tr -d '\r' | head -1)" == "$avd" ]]
    adb -s "emulator-$port" emu kill
    ;;
  smoke)
    export SG_AVD="$avd" SG_SERIAL="emulator-$port"
    exec python3 -B tools/smoke_android.py
    ;;
  doctor)
    flutter doctor
    ;;
  devices)
    flutter devices
    ;;
  run)
    exec flutter run --profile --no-pub -d "${DEVICE:?DEVICE required}"
    ;;
  *) echo 'setup | doctor | devices | build | verify | emulator | smoke | stop | run'; exit 2 ;;
esac
