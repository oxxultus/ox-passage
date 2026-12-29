#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p ../.work
render() {
  node_modules/.bin/openpencil export "$source_fig" --page "$1" -o "../.work/$2.png" --scale "${SCALE:-2}"
  mv "../.work/$2.png" "$2.png"
}
source_fig=Passage-Overview.fig
render '01  홈' Dashboard
render '02  대역 비교' Overlap
if [ "$#" -gt 0 ] && [ "$1" = overview ]; then exit 0; fi
source_fig=Passage.fig
render '01  연결 개요' Passage
render '02  라우팅' Routes
render '03  프로필 추가' Import
render '04  연결 기록' History
render '05  다크 모드' Dark
render '06  앱 아이콘' Icon
render '07  Tailscale' Tailscale
render '08  Tailscale 연결 해제' Offline
render '09  시작하기' Start
