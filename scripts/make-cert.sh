#!/bin/bash
# 처음 한 번: ColorTab 전용 키체인에 자체 서명 코드 서명 인증서를 만든다.
# 빌드마다 같은 인증서로 서명해야 손쉬운 사용 권한이 다시 빌드해도 유지된다.
# 전용 키체인을 써서 로그인 키체인 비밀번호나 허용 대화상자 없이 codesign이 키를 쓰게 한다.
# 키체인 비밀번호는 처음 실행할 때 무작위로 만들어 저장소 밖(PASSFILE, 권한 600)에만 보관한다.
set -euo pipefail
NAME="ColorTab Local Signing"
KC="$HOME/Library/Keychains/colortab-signing.keychain-db"
PASSFILE="$HOME/Library/Application Support/ColorTab/signing-keychain.pass"
if [ ! -f "$PASSFILE" ]; then
  [ -f "$KC" ] && { echo "키체인은 있는데 비밀번호 파일이 없음: $KC 를 지우고 다시 실행" >&2; exit 1; }
  mkdir -p "$(dirname "$PASSFILE")"
  (umask 077; /usr/bin/openssl rand -hex 24 | tr -d '\n' > "$PASSFILE")
fi
KCPASS="$(cat "$PASSFILE")"

if security find-identity -p codesigning "$KC" 2>/dev/null | grep -q "$NAME"; then
  echo "이미 있음: $NAME"; exit 0
fi

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$TMP/cert.cnf" \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
  -name "$NAME" -passout pass:p12 -out "$TMP/id.p12" 2>/dev/null

[ -f "$KC" ] || security create-keychain -p "$KCPASS" "$KC"
security set-keychain-settings "$KC"            # 자동 잠금 끄기
security unlock-keychain -p "$KCPASS" "$KC"
security import "$TMP/id.p12" -k "$KC" -P p12 -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KCPASS" "$KC" >/dev/null
# 검색 목록에 추가(기존 목록 유지)
security list-keychains -d user -s $(security list-keychains -d user | tr -d '"' | grep -v colortab-signing) "$KC"
security find-identity -p codesigning "$KC"
