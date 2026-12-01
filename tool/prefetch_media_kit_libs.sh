#!/usr/bin/env bash
set -euo pipefail

# Pre-fetch media_kit_libs_android_video v1.1.7 native JARs with retry + MD5 check.
# media_kit's Gradle script skips its fragile unretried Java URL download whenever
# these exact files already exist with matching MD5s under build/media_kit_libs_android_video/v1.1.7/.

DIR="build/media_kit_libs_android_video/v1.1.7"
BASE_URL="https://github.com/media-kit/libmpv-android-video-build/releases/download/v1.1.7"
mkdir -p "$DIR"

declare -A EXPECTED_MD5=(
  ["default-arm64-v8a.jar"]="83df25b61193af8fa815e373143ac9af"
  ["default-armeabi-v7a.jar"]="22e21526fefc0a2b8f17adbec9f57590"
  ["default-x86_64.jar"]="6fa26bf0459b11f1c0b0dbc29e5b940d"
  ["default-x86.jar"]="0d742b756dc9d1fcd84ea271d8b68f32"
)

verify_md5() {
  local file="$1"
  local expected="$2"
  [[ -f "$file" ]] || return 1
  local actual
  actual="$(md5sum "$file" | awk '{print $1}')"
  [[ "$actual" == "$expected" ]]
}

for name in "${!EXPECTED_MD5[@]}"; do
  dest="${DIR}/${name}"
  expected="${EXPECTED_MD5[$name]}"

  if verify_md5 "$dest" "$expected"; then
    echo "Cache hit (MD5 OK): ${dest}"
    continue
  fi

  rm -f "$dest"
  echo "Downloading ${name}..."

  downloaded=false
  for attempt in 1 2 3 4 5; do
    if command -v gh >/dev/null 2>&1 && [[ -n "${GH_TOKEN:-}" ]]; then
      if gh release download v1.1.7 \
          --repo media-kit/libmpv-android-video-build \
          --pattern "$name" \
          --dir "$DIR" \
          --clobber && verify_md5 "$dest" "$expected"; then
        downloaded=true
        break
      fi
    fi

    if curl -fSL --retry 4 --retry-all-errors --retry-delay 3 \
        --connect-timeout 20 --max-time 180 \
        -o "$dest" "${BASE_URL}/${name}" && verify_md5 "$dest" "$expected"; then
      downloaded=true
      break
    fi

    echo "Attempt ${attempt} failed for ${name}, backing off..."
    rm -f "$dest"
    sleep $((attempt * 4))
  done

  if [[ "$downloaded" != "true" ]]; then
    echo "ERROR: Failed to download ${name} with valid MD5 (${expected})" >&2
    exit 1
  fi
  echo "Verified ${dest} (${expected})"
done
