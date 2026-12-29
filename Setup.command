#!/bin/bash
# Finder opens this file in Terminal. Closing the menu or pressing Return cancels.
set -u
cd "$(dirname "$0")" || exit 1
printf '%s\n' \
  'MacDict Community' \
  'Setup checks your Mac, then builds and signs a local app.' \
  'Mac 환경을 확인한 뒤 이 컴퓨터에서 앱을 빌드하고 서명합니다.' \
  '' \
  '1  Build only · 빌드만 하기 (build/MacDict.app)' \
  '2  Install for this user · 내 계정에 설치 (~/Applications/MacDict Community.app)' \
  '0  Cancel · 취소'
printf 'Choose 1, 2 or 0 · 번호를 선택하세요 [0] '
IFS= read -r choice || choice=''
case "$choice" in
    1) app="$PWD/build/MacDict.app"; set -- ;;
    2) app="$HOME/Applications/MacDict Community.app"; set -- --install ;;
    *) echo 'Cancelled · 취소했습니다.'; exit 0 ;;
esac
echo 'This may take a few minutes. · 몇 분 정도 걸릴 수 있습니다.'
# setup.sh runs doctor.sh before compiling.
if ! ./scripts/setup.sh "$@"; then
    echo 'Setup failed. Check the error above. · 설치에 실패했습니다. 위 오류를 확인하세요.' >&2
    printf 'Press Return to close · 엔터를 누르면 종료합니다. '
    IFS= read -r _ || true
    exit 1
fi
printf 'Open MacDict Community now? · 지금 앱을 여시겠습니까? [y/N] '
IFS= read -r answer || answer=''
case "$answer" in
    y|Y|yes|YES|예|네)
        if ! /usr/bin/open "$app"; then
            echo 'Could not open the app. · 앱을 열지 못했습니다.' >&2
            exit 1
        fi ;;
esac
