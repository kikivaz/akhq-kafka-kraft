#!/usr/bin/env bash
# 01_install_java.sh — Install Java 17 (required by Kafka 3.x and AKHQ)
set -euo pipefail

echo "=== Installing Java 17 ==="

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y --no-install-recommends openjdk-17-jdk-headless curl wget gnupg2 net-tools lsof

# Verify
java -version

# Set JAVA_HOME system-wide
JAVA_HOME_PATH=$(dirname $(dirname $(readlink -f $(which java))))
cat > /etc/environment <<EOF
JAVA_HOME="${JAVA_HOME_PATH}"
PATH="${JAVA_HOME_PATH}/bin:$PATH"
EOF

echo "JAVA_HOME=${JAVA_HOME_PATH}" >> /etc/profile.d/java.sh
echo "export JAVA_HOME" >> /etc/profile.d/java.sh

echo "=== Java 17 installed — JAVA_HOME=${JAVA_HOME_PATH} ==="
