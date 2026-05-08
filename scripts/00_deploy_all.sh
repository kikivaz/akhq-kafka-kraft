#!/usr/bin/env bash
# 00_deploy_all.sh — Master deploy script. Run as root on the target Ubuntu host.
# Usage:
#   Single node:   sudo bash 00_deploy_all.sh
#   Multi-node:    KAFKA_HOST=<this-node-ip> CLUSTER_UUID=<uuid> NODE_ID=2 sudo -E bash 00_deploy_all.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "${SCRIPT_DIR}")"

# Ensure running as root
[[ $EUID -eq 0 ]] || { echo "ERROR: Run as root (sudo)"; exit 1; }

# Copy config files alongside scripts for install scripts to reference
cp -r "${ROOT_DIR}/config"  "${SCRIPT_DIR}/"
cp -r "${ROOT_DIR}/systemd" "${SCRIPT_DIR}/"

cd "${SCRIPT_DIR}"

echo "╔══════════════════════════════════════════╗"
echo "║   AKHQ + Kafka KRaft — Full Deploy       ║"
echo "╚══════════════════════════════════════════╝"
echo ""

bash 01_install_java.sh
echo ""

bash 02_install_kafka_kraft.sh
echo ""

bash 03_install_akhq.sh
echo ""

echo "╔══════════════════════════════════════════╗"
echo "║   Running functional tests               ║"
echo "╚══════════════════════════════════════════╝"
bash 04_test.sh

echo ""
echo "Deploy complete. Access AKHQ at:"
echo "  http://$(hostname -I | awk '{print $1}'):8080"
echo "  Login: admin / admin123"
