#!/usr/bin/env bash
# 04_test.sh — End-to-end functional tests for Kafka KRaft + AKHQ
set -euo pipefail

KAFKA_DIR="${KAFKA_DIR:-/opt/kafka}"
BOOTSTRAP="${BOOTSTRAP:-localhost:9092}"
AKHQ_URL="${AKHQ_URL:-http://localhost:8080}"
TEST_TOPIC="akhq-test-$(date +%s)"
PASS=0
FAIL=0

# ── Helpers ──────────────────────────────────────────────────────────────────
pass() { echo "  [PASS] $1"; ((PASS++)); }
fail() { echo "  [FAIL] $1"; ((FAIL++)); }
section() { echo ""; echo "── $1 ──────────────────────────────────────────"; }

# ── 1. Kafka KRaft health ─────────────────────────────────────────────────────
section "Kafka KRaft health"

systemctl is-active --quiet kafka \
    && pass "kafka systemd service is active" \
    || fail "kafka systemd service is NOT active"

# Broker API versions confirms KRaft mode (no ZooKeeper dependency)
${KAFKA_DIR}/bin/kafka-broker-api-versions.sh \
    --bootstrap-server ${BOOTSTRAP} &>/dev/null \
    && pass "Broker API versions reachable (KRaft confirmed)" \
    || fail "Cannot reach broker at ${BOOTSTRAP}"

# Confirm KRaft metadata quorum
${KAFKA_DIR}/bin/kafka-metadata-quorum.sh \
    --bootstrap-server ${BOOTSTRAP} describe --status 2>/dev/null | grep -q "LeaderId" \
    && pass "KRaft metadata quorum is healthy (LeaderId present)" \
    || fail "KRaft metadata quorum check failed"

# ── 2. Topic operations ───────────────────────────────────────────────────────
section "Topic operations"

${KAFKA_DIR}/bin/kafka-topics.sh \
    --bootstrap-server ${BOOTSTRAP} \
    --create \
    --topic ${TEST_TOPIC} \
    --partitions 3 \
    --replication-factor 1 &>/dev/null \
    && pass "Created topic: ${TEST_TOPIC} (3 partitions)" \
    || fail "Failed to create topic"

${KAFKA_DIR}/bin/kafka-topics.sh \
    --bootstrap-server ${BOOTSTRAP} \
    --describe \
    --topic ${TEST_TOPIC} | grep -q "PartitionCount: *3" \
    && pass "Topic describes correctly (3 partitions)" \
    || fail "Topic describe failed"

# ── 3. Produce & consume ─────────────────────────────────────────────────────
section "Produce and consume"

echo -e "msg-one\nmsg-two\nmsg-three" | \
    ${KAFKA_DIR}/bin/kafka-console-producer.sh \
    --bootstrap-server ${BOOTSTRAP} \
    --topic ${TEST_TOPIC} &>/dev/null \
    && pass "Produced 3 messages" \
    || fail "Producer failed"

sleep 2

CONSUMED=$(${KAFKA_DIR}/bin/kafka-console-consumer.sh \
    --bootstrap-server ${BOOTSTRAP} \
    --topic ${TEST_TOPIC} \
    --from-beginning \
    --max-messages 3 \
    --timeout-ms 10000 2>/dev/null || true)

echo "${CONSUMED}" | grep -q "msg-one" \
    && pass "Consumed messages successfully" \
    || fail "Consumer did not receive expected messages"

# ── 4. Consumer group ─────────────────────────────────────────────────────────
section "Consumer group"

${KAFKA_DIR}/bin/kafka-console-consumer.sh \
    --bootstrap-server ${BOOTSTRAP} \
    --topic ${TEST_TOPIC} \
    --group test-consumer-group \
    --from-beginning \
    --max-messages 3 \
    --timeout-ms 10000 &>/dev/null || true

${KAFKA_DIR}/bin/kafka-consumer-groups.sh \
    --bootstrap-server ${BOOTSTRAP} \
    --group test-consumer-group \
    --describe 2>/dev/null | grep -q "${TEST_TOPIC}" \
    && pass "Consumer group 'test-consumer-group' visible" \
    || fail "Consumer group not found"

# ── 5. AKHQ health ────────────────────────────────────────────────────────────
section "AKHQ UI health"

systemctl is-active --quiet akhq \
    && pass "akhq systemd service is active" \
    || fail "akhq systemd service is NOT active"

HTTP=$(curl -s -o /dev/null -w "%{http_code}" ${AKHQ_URL}/api/me)
[[ "${HTTP}" == "200" ]] \
    && pass "AKHQ /api/me returns HTTP 200" \
    || fail "AKHQ /api/me returned HTTP ${HTTP}"

# ── 6. AKHQ API checks ────────────────────────────────────────────────────────
section "AKHQ API — topic visibility"

AKHQ_TOPICS=$(curl -s "${AKHQ_URL}/api/local-kraft/topic" \
    -H "Authorization: Basic $(echo -n 'admin:admin123' | base64)" 2>/dev/null || echo "")

echo "${AKHQ_TOPICS}" | grep -q "${TEST_TOPIC}" \
    && pass "Test topic visible in AKHQ API" \
    || fail "Test topic NOT visible in AKHQ API (may need a moment to appear)"

section "AKHQ API — consumer group visibility"

AKHQ_GROUPS=$(curl -s "${AKHQ_URL}/api/local-kraft/group" \
    -H "Authorization: Basic $(echo -n 'admin:admin123' | base64)" 2>/dev/null || echo "")

echo "${AKHQ_GROUPS}" | grep -q "test-consumer-group" \
    && pass "Consumer group visible in AKHQ API" \
    || fail "Consumer group NOT visible in AKHQ API"

# ── 7. Cleanup ────────────────────────────────────────────────────────────────
section "Cleanup"

${KAFKA_DIR}/bin/kafka-topics.sh \
    --bootstrap-server ${BOOTSTRAP} \
    --delete \
    --topic ${TEST_TOPIC} &>/dev/null \
    && pass "Test topic deleted" \
    || fail "Failed to delete test topic"

# ── Summary ───────────────────────────────────────────────────────────────────
echo ""
echo "═══════════════════════════════════════════════"
echo "  Test Results: ${PASS} passed, ${FAIL} failed"
echo "═══════════════════════════════════════════════"
echo ""
echo "  AKHQ UI  : ${AKHQ_URL}"
echo "  Kafka    : ${BOOTSTRAP}"
echo ""

[[ ${FAIL} -eq 0 ]] && exit 0 || exit 1
