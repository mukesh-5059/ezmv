#!/usr/bin/env bash
set -e

export JAVA_HOME=/usr/lib/jvm/java-21-openjdk
export ANDROID_HOME=/opt/android-sdk
export PATH=$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/emulator:$ANDROID_HOME/platform-tools:$PATH

AVD_DIR="$HOME/.android/avd/MiTV_720p.avd"
AVD_CONFIG="$AVD_DIR/config.ini"
EMULATOR_BIN="/opt/android-sdk/emulator/emulator"
GPU_MODE="${TV_EMU_GPU:-host}"

configure_avd() {
  if [ -f "$AVD_CONFIG" ]; then
    sed -i '/^hw.ramSize/d;/^hw.gpu.enabled/d;/^hw.gpu.mode/d' "$AVD_CONFIG"
    printf 'hw.ramSize=1024\nhw.gpu.enabled=yes\nhw.gpu.mode=%s\n' "$GPU_MODE" >> "$AVD_CONFIG"
    sed -i 's/^hw.keyboard=.*/hw.keyboard=yes/' "$AVD_CONFIG"
  fi
}

# Fast path: If AVD already exists, ensure GPU/keyboard/RAM config and launch
if [ -d "$AVD_DIR" ]; then
  configure_avd
  echo "==> Starting 'MiTV_720p' Android TV Emulator (gpu=$GPU_MODE)..."
  exec "$EMULATOR_BIN" -avd MiTV_720p -gpu "$GPU_MODE" -no-snapshot-load
fi

echo "==> AVD not found. Initializing Android TV 720p setup..."
echo "==> Verifying Android TV x86_64 image..."
sdkmanager "system-images;android-36;android-tv;x86_64"
sdkmanager "emulator"

echo "==> Creating AVD 'MiTV_720p'..."
echo "no" | avdmanager create avd -n MiTV_720p -k "system-images;android-36;android-tv;x86_64" -d tv_720p --force

echo "==> Configuring 1024MB RAM, GPU ($GPU_MODE) & Keyboard D-pad..."
configure_avd

echo "==> Launching Android TV Emulator with GPU ($GPU_MODE)..."
exec "$EMULATOR_BIN" -avd MiTV_720p -gpu "$GPU_MODE" -no-snapshot-load
