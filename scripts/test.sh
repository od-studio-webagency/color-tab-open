#!/bin/bash
# Command Line Tools만 설치된 환경에서 swift-testing 경로를 지정해 테스트한다.
# --build-system native: CLT의 기본 빌드 시스템이 swift-testing 매크로 플러그인을 못 찾는 문제를 피한다.
set -euo pipefail
cd "$(dirname "$0")/.."
F="$(xcode-select -p)/Library/Developer/Frameworks"
L="$(xcode-select -p)/Library/Developer/usr/lib"
swift test --build-system native -Xswiftc -F -Xswiftc "$F" -Xlinker -F -Xlinker "$F" -Xlinker -rpath -Xlinker "$F" -Xlinker -rpath -Xlinker "$L" "$@"
