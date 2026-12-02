#!/usr/bin/env bash
# =============================================================================
# Dia-Smart local MQTT certificates (replaces the AWS IoT Core certificates).
#
# Creates a private certificate authority (CA) and signs:
#   broker.crt / broker.key    Mosquitto server cert (valid for LAN_IP, localhost, mosquitto)
#   backend.crt / backend.key  Spring Boot MQTT client cert  (CN=diasmart-backend)
#   outer.crt / outer.key      Outer unit MQTT client cert   (CN=DS-OUTER-0001)
# and writes firmware/outer-unit/src/config/local_certs.h for the outer unit.
#
# Run from Git Bash (Windows), macOS or Linux, from anywhere in the repo:
#   bash local/certs/generate-certs.sh             # create whatever is missing
#   bash local/certs/generate-certs.sh --broker    # re-issue only the broker cert
#   bash local/certs/generate-certs.sh --all       # delete everything and start over
#
# LAN_IP is read from local/.env (default 192.168.137.1). If it changed since the
# last run, the broker cert is re-issued automatically. The CA and client certs
# do not depend on the IP, so the outer unit does not need new certificates.
#
# Guide: docs/local-hosting/certificates.md
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
OUT_DIR="${OUT_DIR:-$SCRIPT_DIR/generated}"
FIRMWARE_HEADER="${FIRMWARE_HEADER:-$REPO_ROOT/firmware/outer-unit/src/config/local_certs.h}"
ENV_FILE="$REPO_ROOT/local/.env"

CA_DAYS=3650
LEAF_DAYS=1825
OUTER_CN="${OUTER_CN:-DS-OUTER-0001}"
BACKEND_CN="diasmart-backend"

MODE="missing"
case "${1:-}" in
  "") ;;
  --broker) MODE="broker" ;;
  --all) MODE="all" ;;
  -h|--help) sed -n '2,22p' "$0"; exit 0 ;;
  *) echo "Unknown option: $1 (use --broker, --all or --help)" >&2; exit 1 ;;
esac

command -v openssl >/dev/null 2>&1 || {
  echo "openssl not found. Use Git Bash (it includes openssl) or see certificates.md." >&2
  exit 1
}

# --- LAN_IP --------------------------------------------------------------------
LAN_IP="${LAN_IP:-}"
if [[ -z "$LAN_IP" && -f "$ENV_FILE" ]]; then
  LAN_IP="$(grep -E '^[[:space:]]*LAN_IP=' "$ENV_FILE" | tail -n1 | cut -d= -f2- | tr -d '[:space:]"'"'" || true)"
fi
LAN_IP="${LAN_IP:-192.168.137.1}"
if ! [[ "$LAN_IP" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]]; then
  echo "LAN_IP '$LAN_IP' is not an IPv4 address." >&2
  exit 1
fi

# OpenSSL 3 writes PKCS#8 keys by default. The backend's MqttConfig and the
# ESP32 expect the traditional "BEGIN RSA PRIVATE KEY" format.
TRADITIONAL=""
if openssl version | grep -qE '^OpenSSL 3'; then TRADITIONAL="-traditional"; fi

if [[ "$MODE" == "all" ]]; then
  rm -rf "$OUT_DIR"
fi
mkdir -p "$OUT_DIR"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

new_key() { # <out.key>
  openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$TMP/k.pem" 2>/dev/null
  openssl rsa -in "$TMP/k.pem" $TRADITIONAL -out "$1" 2>/dev/null
}

# Subjects and extensions go through config files instead of -subj, because
# Git Bash would rewrite "/CN=..." into a Windows path.
write_conf() { # <file> <CN> <extensions section body>
  cat > "$1" <<EOF
[req]
prompt = no
distinguished_name = dn
[dn]
O = Dia-Smart Local
CN = $2
[ext]
$3
EOF
}

# --- Certificate authority ---------------------------------------------------------
if [[ ! -f "$OUT_DIR/ca.crt" || ! -f "$OUT_DIR/ca.key" ]]; then
  echo "Creating local CA ..."
  new_key "$OUT_DIR/ca.key"
  write_conf "$TMP/ca.cnf" "Dia-Smart Local CA" \
"basicConstraints = critical, CA:TRUE
keyUsage = critical, keyCertSign, cRLSign
subjectKeyIdentifier = hash"
  openssl req -new -x509 -sha256 -days "$CA_DAYS" -key "$OUT_DIR/ca.key" \
    -config "$TMP/ca.cnf" -extensions ext -out "$OUT_DIR/ca.crt"
  # A new CA invalidates every certificate signed by the old one.
  rm -f "$OUT_DIR"/{broker,backend,outer}.{crt,key} "$OUT_DIR/broker.ip"
fi

sign_leaf() { # <name> <CN> <extensions>
  local name="$1"
  echo "Issuing $name certificate (CN=$2) ..."
  new_key "$OUT_DIR/$name.key"
  write_conf "$TMP/$name.cnf" "$2" "$3"
  openssl req -new -sha256 -key "$OUT_DIR/$name.key" -config "$TMP/$name.cnf" -out "$TMP/$name.csr"
  openssl x509 -req -sha256 -days "$LEAF_DAYS" -in "$TMP/$name.csr" \
    -CA "$OUT_DIR/ca.crt" -CAkey "$OUT_DIR/ca.key" -CAcreateserial -CAserial "$OUT_DIR/ca.srl" \
    -extfile "$TMP/$name.cnf" -extensions ext -out "$OUT_DIR/$name.crt" 2>/dev/null
}

# --- Broker (server) certificate -----------------------------------------------------------
# The IP is listed both as an IP entry (Java, browsers, mosquitto clients) and as
# a DNS entry: the ESP32's mbedTLS 2.x only compares the host against DNS entries.
PREV_IP="$(cat "$OUT_DIR/broker.ip" 2>/dev/null || true)"
if [[ "$MODE" == "broker" || ! -f "$OUT_DIR/broker.crt" || "$PREV_IP" != "$LAN_IP" ]]; then
  [[ -n "$PREV_IP" && "$PREV_IP" != "$LAN_IP" ]] && echo "LAN_IP changed: $PREV_IP -> $LAN_IP"
  sign_leaf broker "$LAN_IP" \
"basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature, keyEncipherment
extendedKeyUsage = serverAuth
subjectAltName = IP:$LAN_IP, DNS:$LAN_IP, DNS:mosquitto, DNS:localhost, IP:127.0.0.1"
  echo "$LAN_IP" > "$OUT_DIR/broker.ip"
fi

CLIENT_EXT="basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature, keyEncipherment
extendedKeyUsage = clientAuth"

# --- Client certificates ----------------------------------------------------------------------
[[ -f "$OUT_DIR/backend.crt" ]] || sign_leaf backend "$BACKEND_CN" "$CLIENT_EXT"
OUTER_CHANGED=0
if [[ ! -f "$OUT_DIR/outer.crt" ]]; then
  sign_leaf outer "$OUTER_CN" "$CLIENT_EXT"
  OUTER_CHANGED=1
fi

# --- Firmware header ---------------------------------------------------------------------------
# Same variable names as aws_certs.h, so the local firmware build only swaps the include.
write_header() {
  mkdir -p "$(dirname "$FIRMWARE_HEADER")"
  {
    echo "// GENERATED by local/certs/generate-certs.sh - do not edit or commit."
    echo "// Local Mosquitto certificates for the outer unit (CN=$OUTER_CN)."
    echo "#ifndef LOCAL_CERTS_H"
    echo "#define LOCAL_CERTS_H"
    echo "#include <pgmspace.h>"
    echo
    echo "// Local CA (verifies the laptop broker)"
    echo 'const char AWS_CERT_CA[] PROGMEM = R"EOF('
    tr -d '\r' < "$OUT_DIR/ca.crt"
    echo ')EOF";'
    echo
    echo "// Outer unit client certificate"
    echo 'const char AWS_CERT_CRT[] PROGMEM = R"EOF('
    tr -d '\r' < "$OUT_DIR/outer.crt"
    echo ')EOF";'
    echo
    echo "// Outer unit private key"
    echo 'const char AWS_CERT_PRIVATE[] PROGMEM = R"EOF('
    tr -d '\r' < "$OUT_DIR/outer.key"
    echo ')EOF";'
    echo
    echo "#endif"
  } > "$FIRMWARE_HEADER"
}
if [[ "$OUTER_CHANGED" == 1 || ! -f "$FIRMWARE_HEADER" ]] \
   || ! grep -qF "$(sed -n 2p "$OUT_DIR/outer.crt")" "$FIRMWARE_HEADER"; then
  write_header
  echo "Wrote firmware header: $FIRMWARE_HEADER  (re-flash the outer unit)"
fi

# --- Check ------------------------------------------------------------------------------------
openssl verify -CAfile "$OUT_DIR/ca.crt" "$OUT_DIR/broker.crt" "$OUT_DIR/backend.crt" "$OUT_DIR/outer.crt" >/dev/null
rm -f "$OUT_DIR/ca.srl"

echo
echo "Certificates ready in $OUT_DIR"
echo "  Broker valid for: $LAN_IP, mosquitto, localhost, 127.0.0.1"
echo "  Keep ca.key private. Do not commit anything in this folder."
