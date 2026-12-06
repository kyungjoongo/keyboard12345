#!/bin/bash
set -e

# ── StyloKey 빌드 & Firebase Hosting 배포 ─────────────────────────────────

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APK_DIR="$PROJECT_DIR/build/app/outputs/flutter-apk"
RELEASE_TAG="v1.0.2"

echo "══════════════════════════════════════════"
echo "  StyloKey 빌드 & 배포"
echo "══════════════════════════════════════════"

# 1. 릴리즈 빌드
echo ""
echo "▶ [1/3] 릴리즈 APK 빌드 중..."
cd "$PROJECT_DIR"
flutter build apk --release

# 2. 타임스탬프 파일명으로 복사
echo ""
echo "▶ [2/3] GitHub Release APK 업로드 중..."
cp "$APK_DIR/app-release.apk" "$PROJECT_DIR/build/stylokey_latest.apk"
if gh release view "$RELEASE_TAG" --repo kyungjoongo/keyboard12345 >/dev/null 2>&1; then
  gh release upload "$RELEASE_TAG" "$PROJECT_DIR/build/stylokey_latest.apk" \
    --repo kyungjoongo/keyboard12345 --clobber
else
  gh release create "$RELEASE_TAG" "$PROJECT_DIR/build/stylokey_latest.apk" \
    --repo kyungjoongo/keyboard12345 --title "StyloKey 1.0.2" \
    --notes "빠른 연속 입력 안정화 버전"
fi

echo "▶ [3/3] Firebase Hosting 배포 중..."
firebase deploy --only hosting --project stylokey

echo ""
echo "══════════════════════════════════════════"
echo "  ✅ 배포 완료!"
echo "  🌐 https://stylokey.web.app"
echo "  📦 https://github.com/kyungjoongo/keyboard12345/releases/download/$RELEASE_TAG/stylokey_latest.apk"
echo "══════════════════════════════════════════"
