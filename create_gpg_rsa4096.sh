#!/usr/bin/env bash
set -euo pipefail

# ─────────────────────────────────────────────────────────────────────────────
# This script generates a 4096-bit RSA GPG key.
# NOTE: RSA 4096 is chosen as the standard because YubiKey 4 only supports RSA
# (up to 4096-bit) and does not support ECC.
# ─────────────────────────────────────────────────────────────────────────────

# Ask for name and email
read -p "Enter your full name: " NAME_REAL
read -p "Enter your email address: " NAME_EMAIL

# Sanitize email for directory name
SAFE_EMAIL="$(printf '%s' "$NAME_EMAIL" | tr '@' '_' | tr -c 'A-Za-z0-9._-' '_')"

# Set path using format $(pwd)/gpg-email/
GNUPGHOME="$PWD/gpg-${SAFE_EMAIL}"

mkdir -p "$GNUPGHOME"
chmod 700 "$GNUPGHOME"

# ─── gpg.conf hardening ─────────────────────────────────────────────
GPG_CONF="$GNUPGHOME/gpg.conf"
if [[ ! -f "$GPG_CONF" ]]; then
  cat > "$GPG_CONF" <<'GPGEOF'
# Hardened GPG configuration
personal-cipher-preferences AES256 AES192 AES
personal-digest-preferences SHA512 SHA384 SHA256
personal-compress-preferences ZLIB BZIP2 ZIP Uncompressed
default-preference-list SHA512 SHA384 SHA256 AES256 AES192 AES ZLIB BZIP2 ZIP Uncompressed
cert-digest-algo SHA512
s2k-digest-algo SHA512
s2k-cipher-algo AES256
charset utf-8
no-comments
no-emit-version
no-symkey-cache
throw-keyids
keyid-format 0xlong
with-fingerprint
list-options show-uid-validity
verify-options show-uid-validity
GPGEOF
  echo "Wrote gpg.conf with hardened cipher/digest preferences"
fi

# ─── scdaemon.conf (Fix for "No such device" error) ─────────────────
SCD_CONF="$GNUPGHOME/scdaemon.conf"
if [[ ! -f "$SCD_CONF" ]]; then
  echo "disable-ccid" > "$SCD_CONF"
  echo "Wrote scdaemon.conf to fix smartcard detection"
fi

# ─── .envrc (For direnv users) ──────────────────────────────────────
ENVRC="$GNUPGHOME/.envrc"
if [[ ! -f "$ENVRC" ]]; then
  echo "export GNUPGHOME=\$(pwd)" > "$ENVRC"
  echo "Wrote .envrc for automatic GNUPGHOME setting (requires direnv)"
fi

export GNUPGHOME


# ─── Generate Primary Key ─────────────────────────────────────────────
KEYCONF="$(mktemp)"
cat >"$KEYCONF" <<EOF
%echo Generating primary key
Key-Type: RSA
Key-Length: 4096
Key-Usage: cert
Name-Real: ${NAME_REAL}
Name-Email: ${NAME_EMAIL}
Expire-Date: 0
%no-protection
%commit
EOF

echo "Using GNUPGHOME: $GNUPGHOME"
echo "Generating primary key for: ${NAME_REAL} <${NAME_EMAIL}>"
gpg --batch --generate-key "$KEYCONF"
rm -f "$KEYCONF"

# ─── Find Fingerprint ──────────────────────────────────────────────────
FPR="$(gpg --list-secret-keys --with-colons "$NAME_EMAIL" | awk -F: '/^fpr:/ {print $10; exit}')"

if [[ -z "$FPR" ]]; then
    echo "ERROR: fingerprint not found"
    exit 1
fi

echo "Primary Key Fingerprint: $FPR"

# ─── Generate Subkeys ─────────────────────────────────────────────────
echo "Adding Sign, Encrypt, and Authenticate subkeys..."
# Usage: gpg --quick-add-key FPR ALGO USAGE EXPIRE
gpg --batch --quick-add-key "$FPR" rsa4096 sign 0
gpg --batch --quick-add-key "$FPR" rsa4096 encrypt 0
gpg --batch --quick-add-key "$FPR" rsa4096 auth 0

# ─── Export backups as ASCII armored files ────────────────────────────
BACKUP_DIR="$GNUPGHOME/backups"
mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"

echo "Exporting keys for storage/YubiKey..."
gpg --armor --export "$FPR" >"$BACKUP_DIR/public.asc"
gpg --armor --export-secret-keys "$FPR" >"$BACKUP_DIR/master.asc"
gpg --armor --export-secret-subkeys "$FPR" >"$BACKUP_DIR/subkeys.asc"

# Export revocation certificate if it exists
REV_FILE="$GNUPGHOME/openpgp-revocs.d/${FPR}.rev"
if [[ -f "$REV_FILE" ]]; then
    cp "$REV_FILE" "$BACKUP_DIR/revoke.asc"
fi

# Save a summary of the key
gpg --list-secret-keys --keyid-format LONG "$FPR" >"$BACKUP_DIR/key-summary.txt"
gpg --fingerprint "$FPR" >>"$BACKUP_DIR/key-summary.txt"

chmod 600 "$BACKUP_DIR"/* || true

cat <<EOF

GPG key created and exported successfully.

GNUPGHOME:
  $GNUPGHOME

Backups in $BACKUP_DIR:
  public.asc
  master.asc (MASTER SECRET KEY - KEEP SAFE)
  subkeys.asc (SUBKEYS SECRET KEY)
  revoke.asc
  key-summary.txt

You can now use these to move subkeys to your YubiKey.
EOF
