#!/usr/bin/env bash
# 03_install_akhq.sh — Install AKHQ 0.25.0 as a systemd service on Ubuntu
set -euo pipefail

AKHQ_VERSION="0.25.0"
AKHQ_USER="akhq"
AKHQ_INSTALL_DIR="/opt/akhq"
AKHQ_CONF_DIR="/etc/akhq"
AKHQ_LOG_DIR="/var/log/akhq"
AKHQ_JAR="akhq-${AKHQ_VERSION}-all.jar"
AKHQ_DOWNLOAD_URL="https://github.com/tchiotludo/akhq/releases/download/${AKHQ_VERSION}/${AKHQ_JAR}"

echo "=== Installing AKHQ ${AKHQ_VERSION} ==="

# ── Create user & directories ────────────────────────────────────────────────
id -u ${AKHQ_USER} &>/dev/null || useradd -r -s /bin/false -d ${AKHQ_INSTALL_DIR} ${AKHQ_USER}
mkdir -p ${AKHQ_INSTALL_DIR} ${AKHQ_CONF_DIR} ${AKHQ_LOG_DIR}

# ── Download AKHQ jar ────────────────────────────────────────────────────────
if [[ ! -f "${AKHQ_INSTALL_DIR}/${AKHQ_JAR}" ]]; then
    echo "Downloading AKHQ ${AKHQ_VERSION}..."
    wget -q --show-progress "${AKHQ_DOWNLOAD_URL}" -O "${AKHQ_INSTALL_DIR}/${AKHQ_JAR}"
fi

# Create a stable symlink so the service file doesn't need updating on upgrade
ln -sf "${AKHQ_INSTALL_DIR}/${AKHQ_JAR}" "${AKHQ_INSTALL_DIR}/akhq.jar"

# ── Deploy application.yml ───────────────────────────────────────────────────
cp config/akhq/application.yml ${AKHQ_CONF_DIR}/application.yml

# ── Set permissions ──────────────────────────────────────────────────────────
chown -R ${AKHQ_USER}:${AKHQ_USER} ${AKHQ_INSTALL_DIR} ${AKHQ_CONF_DIR} ${AKHQ_LOG_DIR}
chmod 750 ${AKHQ_INSTALL_DIR} ${AKHQ_CONF_DIR}
chmod 640 ${AKHQ_CONF_DIR}/application.yml

# ── Deploy systemd service ───────────────────────────────────────────────────
cp systemd/akhq.service /etc/systemd/system/akhq.service
sed -i "s|__AKHQ_INSTALL_DIR__|${AKHQ_INSTALL_DIR}|g" /etc/systemd/system/akhq.service
sed -i "s|__AKHQ_CONF_DIR__|${AKHQ_CONF_DIR}|g"       /etc/systemd/system/akhq.service
sed -i "s|__AKHQ_LOG_DIR__|${AKHQ_LOG_DIR}|g"         /etc/systemd/system/akhq.service
sed -i "s|__AKHQ_USER__|${AKHQ_USER}|g"               /etc/systemd/system/akhq.service

systemctl daemon-reload
systemctl enable akhq
systemctl start akhq

# ── Verify ───────────────────────────────────────────────────────────────────
echo "Waiting for AKHQ to start (may take 15-20s)..."
sleep 20

if systemctl is-active --quiet akhq; then
    echo "=== AKHQ is running ==="
    # Quick HTTP health check
    HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" http://localhost:8080/api/me || echo "000")
    if [[ "${HTTP_CODE}" == "200" ]]; then
        echo "Health check: OK (HTTP ${HTTP_CODE})"
    else
        echo "WARN: HTTP check returned ${HTTP_CODE} — AKHQ may still be initializing"
    fi
    echo ""
    echo "AKHQ UI: http://$(hostname -I | awk '{print $1}'):8080"
    echo "Default login: admin / admin123"
else
    echo "ERROR: AKHQ failed to start. Check: journalctl -u akhq -n 80"
    exit 1
fi

echo "=== Done ==="
