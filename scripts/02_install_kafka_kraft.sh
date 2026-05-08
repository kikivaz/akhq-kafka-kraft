#!/usr/bin/env bash
# 02_install_kafka_kraft.sh
# Installs Apache Kafka 3.7.1 in KRaft mode (no ZooKeeper) on Ubuntu.
# Supports: single-node (combined broker+controller) and multi-node.
set -euo pipefail

# ── Config — edit before running ────────────────────────────────────────────
KAFKA_VERSION="3.7.1"
SCALA_VERSION="2.13"
KAFKA_USER="kafka"
KAFKA_INSTALL_DIR="/opt/kafka"
KAFKA_DATA_DIR="/var/lib/kafka/data"
KAFKA_LOG_DIR="/var/log/kafka"

# KRaft node settings
NODE_ID="${NODE_ID:-1}"                          # unique per node (1,2,3...)
PROCESS_ROLES="${PROCESS_ROLES:-broker,controller}"  # combined for single-node
                                                     # broker OR controller for multi-node
# Quorum voters: format is id@host:port,id@host:port
# For single node: "1@localhost:9093"
# For 3-node:      "1@node1:9093,2@node2:9093,3@node3:9093"
CONTROLLER_QUORUM_VOTERS="${CONTROLLER_QUORUM_VOTERS:-1@localhost:9093}"

# Listener address (use actual IP for remote access)
KAFKA_HOST="${KAFKA_HOST:-localhost}"
# ────────────────────────────────────────────────────────────────────────────

KAFKA_TARBALL="kafka_${SCALA_VERSION}-${KAFKA_VERSION}.tgz"
KAFKA_DOWNLOAD_URL="https://downloads.apache.org/kafka/${KAFKA_VERSION}/${KAFKA_TARBALL}"

echo "=== Installing Kafka ${KAFKA_VERSION} in KRaft mode ==="

# ── Create user ──────────────────────────────────────────────────────────────
id -u ${KAFKA_USER} &>/dev/null || useradd -r -s /bin/false -d ${KAFKA_INSTALL_DIR} ${KAFKA_USER}

# ── Download & extract ───────────────────────────────────────────────────────
mkdir -p /tmp/kafka-install
cd /tmp/kafka-install

if [[ ! -f "${KAFKA_TARBALL}" ]]; then
    echo "Downloading Kafka ${KAFKA_VERSION}..."
    wget -q --show-progress "${KAFKA_DOWNLOAD_URL}" -O "${KAFKA_TARBALL}"
fi

mkdir -p ${KAFKA_INSTALL_DIR}
tar -xzf "${KAFKA_TARBALL}" --strip-components=1 -C ${KAFKA_INSTALL_DIR}

# ── Create directories ───────────────────────────────────────────────────────
mkdir -p ${KAFKA_DATA_DIR} ${KAFKA_LOG_DIR}
chown -R ${KAFKA_USER}:${KAFKA_USER} ${KAFKA_INSTALL_DIR} ${KAFKA_DATA_DIR} ${KAFKA_LOG_DIR}

# ── Deploy server.properties ─────────────────────────────────────────────────
cp /tmp/kafka-install/../config/kafka/server.properties ${KAFKA_INSTALL_DIR}/config/kraft/server.properties
# Substitute runtime values
sed -i "s/__NODE_ID__/${NODE_ID}/g"                                 ${KAFKA_INSTALL_DIR}/config/kraft/server.properties
sed -i "s/__PROCESS_ROLES__/${PROCESS_ROLES}/g"                     ${KAFKA_INSTALL_DIR}/config/kraft/server.properties
sed -i "s/__CONTROLLER_QUORUM_VOTERS__/${CONTROLLER_QUORUM_VOTERS}/g" ${KAFKA_INSTALL_DIR}/config/kraft/server.properties
sed -i "s/__KAFKA_HOST__/${KAFKA_HOST}/g"                           ${KAFKA_INSTALL_DIR}/config/kraft/server.properties

# ── Generate cluster UUID and format storage ─────────────────────────────────
# The UUID must be the same on every node in the cluster.
# Generate once on node 1, then pass CLUSTER_UUID env var on other nodes.
if [[ -z "${CLUSTER_UUID:-}" ]]; then
    echo "Generating new cluster UUID (first node)..."
    CLUSTER_UUID=$(${KAFKA_INSTALL_DIR}/bin/kafka-storage.sh random-uuid)
    echo "CLUSTER_UUID=${CLUSTER_UUID}"
    echo "  ↑ Copy this and set CLUSTER_UUID env var before running on other nodes!"
fi

${KAFKA_INSTALL_DIR}/bin/kafka-storage.sh format \
    -t "${CLUSTER_UUID}" \
    -c ${KAFKA_INSTALL_DIR}/config/kraft/server.properties

chown -R ${KAFKA_USER}:${KAFKA_USER} ${KAFKA_DATA_DIR}

# ── Deploy systemd service ───────────────────────────────────────────────────
cp /tmp/kafka-install/../systemd/kafka.service /etc/systemd/system/kafka.service
sed -i "s|__KAFKA_INSTALL_DIR__|${KAFKA_INSTALL_DIR}|g" /etc/systemd/system/kafka.service
sed -i "s|__KAFKA_USER__|${KAFKA_USER}|g"               /etc/systemd/system/kafka.service
sed -i "s|__KAFKA_LOG_DIR__|${KAFKA_LOG_DIR}|g"         /etc/systemd/system/kafka.service

systemctl daemon-reload
systemctl enable kafka
systemctl start kafka

# ── Verify ───────────────────────────────────────────────────────────────────
echo "Waiting for Kafka to start..."
sleep 10

if systemctl is-active --quiet kafka; then
    echo "=== Kafka KRaft is running ==="
    ${KAFKA_INSTALL_DIR}/bin/kafka-broker-api-versions.sh \
        --bootstrap-server localhost:9092 2>/dev/null | head -5 || true
else
    echo "ERROR: Kafka failed to start. Check: journalctl -u kafka -n 50"
    exit 1
fi

echo ""
echo "Bootstrap server: ${KAFKA_HOST}:9092"
echo "KRaft controller port: ${KAFKA_HOST}:9093"
echo ""
echo "=== Done ==="
