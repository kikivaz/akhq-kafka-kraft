# AKHQ Kafka UI — KRaft Bare Metal (Ubuntu)

Production-ready setup for [AKHQ](https://akhq.io) (Kafka UI) with Apache Kafka running in **KRaft mode** (no ZooKeeper) on Ubuntu bare metal.

---

## Stack

| Component | Version |
|-----------|---------|
| Apache Kafka (KRaft) | 3.7.1 |
| AKHQ | 0.25.0 |
| Java | 17 (OpenJDK) |
| OS | Ubuntu 20.04 / 22.04 |

---

## Repository Structure

```
akhq-kafka-kraft/
├── config/
│   ├── kafka/
│   │   └── server.properties       # Kafka KRaft configuration
│   └── akhq/
│       └── application.yml         # AKHQ connection + auth config
├── scripts/
│   ├── 00_deploy_all.sh            # Master deploy (runs all steps)
│   ├── 01_install_java.sh          # Java 17 install
│   ├── 02_install_kafka_kraft.sh   # Kafka KRaft install + format storage
│   ├── 03_install_akhq.sh          # AKHQ install as systemd service
│   └── 04_test.sh                  # Functional test suite
└── systemd/
    ├── kafka.service               # Kafka systemd unit
    └── akhq.service                # AKHQ systemd unit
```

---

## Prerequisites

- Ubuntu 20.04 or 22.04
- Root / sudo access
- Outbound internet access to download packages (or mirror the binaries internally)
- Ports open: `9092` (Kafka broker), `9093` (KRaft controller), `8080` (AKHQ UI)

---

## Quick Deploy — Single Node

Clone the repo on your target server and run the master script:

```bash
git clone https://github.com/kikivaz/akhq-kafka-kraft.git
cd akhq-kafka-kraft
sudo bash scripts/00_deploy_all.sh
```

That's it. The script will:
1. Install Java 17
2. Download and install Kafka 3.7.1 in KRaft mode
3. Format KRaft storage with a generated cluster UUID
4. Start Kafka as a systemd service
5. Download and install AKHQ 0.25.0
6. Start AKHQ as a systemd service
7. Run the full functional test suite

Once complete, open the UI at:

```
http://<server-ip>:8080
```

| Username | Password | Role |
|----------|----------|------|
| admin | admin123 | Full access |
| readonly | readonly123 | Read-only |

> **Change these passwords** before exposing to a network — see [Configuration](#configuration).

---

## Multi-Node Cluster Deploy

KRaft requires that every node in the cluster shares the same **cluster UUID** and knows all controller voters upfront.

### Step 1 — Plan your topology

Decide which nodes are controllers, brokers, or both. Example 3-node combined cluster:

| Node | IP | NODE_ID | PROCESS_ROLES |
|------|----|---------|---------------|
| node1 | 10.0.1.11 | 1 | broker,controller |
| node2 | 10.0.1.12 | 2 | broker,controller |
| node3 | 10.0.1.13 | 3 | broker,controller |

### Step 2 — Deploy node 1 and capture the cluster UUID

```bash
# On node1
git clone https://github.com/kikivaz/akhq-kafka-kraft.git
cd akhq-kafka-kraft

KAFKA_HOST=10.0.1.11 \
NODE_ID=1 \
PROCESS_ROLES=broker,controller \
CONTROLLER_QUORUM_VOTERS="1@10.0.1.11:9093,2@10.0.1.12:9093,3@10.0.1.13:9093" \
sudo -E bash scripts/00_deploy_all.sh
```

The install script prints the generated `CLUSTER_UUID` — copy it.

### Step 3 — Deploy remaining nodes using the same UUID

```bash
# On node2
git clone https://github.com/kikivaz/akhq-kafka-kraft.git
cd akhq-kafka-kraft

KAFKA_HOST=10.0.1.12 \
NODE_ID=2 \
CLUSTER_UUID=<uuid-from-node1> \
PROCESS_ROLES=broker,controller \
CONTROLLER_QUORUM_VOTERS="1@10.0.1.11:9093,2@10.0.1.12:9093,3@10.0.1.13:9093" \
sudo -E bash scripts/00_deploy_all.sh
```

```bash
# On node3
KAFKA_HOST=10.0.1.13 \
NODE_ID=3 \
CLUSTER_UUID=<uuid-from-node1> \
PROCESS_ROLES=broker,controller \
CONTROLLER_QUORUM_VOTERS="1@10.0.1.11:9093,2@10.0.1.12:9093,3@10.0.1.13:9093" \
sudo -E bash scripts/00_deploy_all.sh
```

### Step 4 — Update AKHQ bootstrap servers

Edit `config/akhq/application.yml` and list all broker addresses:

```yaml
akhq:
  connections:
    local-kraft:
      properties:
        bootstrap.servers: "10.0.1.11:9092,10.0.1.12:9092,10.0.1.13:9092"
```

Then redeploy AKHQ on one node:

```bash
sudo bash scripts/03_install_akhq.sh
```

---

## Running Tests Only

If Kafka and AKHQ are already running, run the test suite standalone:

```bash
# Single node (defaults)
sudo bash scripts/04_test.sh

# Custom endpoints
BOOTSTRAP=10.0.1.11:9092 AKHQ_URL=http://10.0.1.11:8080 \
  sudo bash scripts/04_test.sh
```

The test suite checks:

- Kafka systemd service active
- KRaft metadata quorum healthy (LeaderId present)
- Topic create / describe / delete
- Produce 3 messages → consume back
- Consumer group visibility
- AKHQ `/api/me` returns HTTP 200
- Test topic and consumer group visible via AKHQ API

---

## Configuration

### Kafka — `config/kafka/server.properties`

Key settings to review before deploying:

| Setting | Default | Notes |
|---------|---------|-------|
| `log.retention.hours` | 168 (7 days) | Adjust to your storage capacity |
| `log.dirs` | `/var/lib/kafka/data` | Use a dedicated disk mount |
| `default.replication.factor` | 1 | Set to 3 for multi-node |
| `min.insync.replicas` | 1 | Set to 2 for multi-node |
| `auto.create.topics.enable` | false | Enforce explicit creation |
| `message.max.bytes` | 10 MB | Increase if needed |

### AKHQ — `config/akhq/application.yml`

**Change passwords before production use:**

```yaml
akhq:
  security:
    users:
      - username: admin
        password: "your-secure-password"   # plain text or bcrypt hash
```

To use a bcrypt hash:
```bash
# Generate hash
htpasswd -bnBC 10 "" your-password | tr -d ':\n'
```

Then prefix with `{bcrypt}` in the config:
```yaml
password: "{bcrypt}$2y$10$..."
```

**Add a Schema Registry** (if applicable):
```yaml
akhq:
  connections:
    local-kraft:
      schema-registry:
        url: "http://localhost:8081"
        type: "confluent"
```

**Add Kafka Connect:**
```yaml
akhq:
  connections:
    local-kraft:
      connect:
        - name: "local-connect"
          url: "http://localhost:8083"
```

---

## Service Management

```bash
# Kafka
sudo systemctl status kafka
sudo systemctl restart kafka
sudo journalctl -u kafka -f

# AKHQ
sudo systemctl status akhq
sudo systemctl restart akhq
sudo journalctl -u akhq -f
```

### Useful Kafka CLI commands

```bash
# Cluster health
/opt/kafka/bin/kafka-metadata-quorum.sh --bootstrap-server localhost:9092 describe --status

# List topics
/opt/kafka/bin/kafka-topics.sh --bootstrap-server localhost:9092 --list

# Consumer group lag
/opt/kafka/bin/kafka-consumer-groups.sh --bootstrap-server localhost:9092 --describe --all-groups

# Rolling restart (drain first)
/opt/kafka/bin/kafka-leader-election.sh --bootstrap-server localhost:9092 --election-type preferred --all-topic-partitions
```

---

## Upgrading AKHQ

```bash
# Edit version in the script
AKHQ_VERSION="0.25.1"   # update to new version

sudo bash scripts/03_install_akhq.sh
```

The install script symlinks `akhq.jar → akhq-<version>-all.jar`, so the systemd service picks up the new version automatically on restart.

---

## Troubleshooting

| Symptom | Check |
|---------|-------|
| Kafka won't start | `journalctl -u kafka -n 100` — look for `storage not formatted` |
| KRaft quorum not forming | Verify all voters are reachable on port 9093, same CLUSTER_UUID |
| AKHQ shows no topics | Check `bootstrap.servers` in `application.yml` matches running Kafka |
| AKHQ 401 on API | Credentials wrong — default is `admin / admin123` |
| Port 8080 not reachable | Check firewall: `ufw allow 8080` |
| High consumer lag visible | Check partition count and consumer group assignment in AKHQ UI |

---

## Security Hardening (Production)

- [ ] Change default AKHQ passwords or integrate LDAP/OIDC
- [ ] Enable TLS for Kafka inter-broker and client connections (`server.properties` + `application.yml` SSL section)
- [ ] Bind AKHQ to internal interface only; put Nginx/HAProxy in front with TLS termination
- [ ] Enable Kafka ACLs (`authorizer.class.name=org.apache.kafka.metadata.authorizer.StandardAuthorizer`)
- [ ] Set `KAFKA_JMX_OPTS` to require authentication for JMX
- [ ] Rotate the JWT secret in `application.yml` (`akhq.micronaut.security.token.jwt.signatures.secret.generator.secret`)
