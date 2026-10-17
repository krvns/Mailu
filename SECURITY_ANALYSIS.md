# Application Security & Reverse Engineering Audit Report

**Target Codebase:** [Mailu](file:///Users/pavkry/Documents/_projects/git/hub/techiknow/Mailu)  
**Host Architecture / Environment Tested:** macOS (Darwin arm64) / Docker Compose Architecture  
**Audit Scope:** Full static analysis, deterministic dependency grep, container configuration audit, dynamic execution vector inspection, and network egress analysis.

---

### Phase 1: Local Pre-Flight & Reconnaissance Findings

* **Binary Blobs & Archives:** Zero checked-in compiled binary artifacts (`.so`, `.dylib`, `.dll`, `.exe`, `.bin`, `.wasm`) detected in git tracking.
* **Build Hooks & Scripts:** [package.json](file:///Users/pavkry/Documents/_projects/git/hub/techiknow/Mailu/core/admin/assets/package.json) contains no `preinstall`/`postinstall` lifecycle hooks and explicitly suppresses lifecycle scripts for dependencies via `allowScripts`. Python setup files ([podop/setup.py](file:///Users/pavkry/Documents/_projects/git/hub/techiknow/Mailu/core/base/libs/podop/setup.py), [socrate/setup.py](file:///Users/pavkry/Documents/_projects/git/hub/techiknow/Mailu/core/base/libs/socrate/setup.py)) are clean package declarations.
* **Docker Socket References:** Reference in [configuration.py:8](file:///Users/pavkry/Documents/_projects/git/hub/techiknow/Mailu/core/admin/mailu/configuration.py#L8) is dead legacy configuration; live Docker socket access (`unix:///var/run/docker.sock`) is confined exclusively to the test runner harness [tests/compose/test.py:17](file:///Users/pavkry/Documents/_projects/git/hub/techiknow/Mailu/tests/compose/test.py#L17).

---

### Phase 2: Systematic Attack Surface Audit

#### 1. Executive Verdict: `SAFE`
Mailu is a legitimate, container-orchestrated mail distribution with no evidence of malware, backdoors, or malicious data exfiltration. However, it is fundamentally incompatible with and unsafe for direct bare-metal host execution due to hardcoded Linux container filesystem paths and container-presence checks; it must only be deployed inside isolated container runtimes with outbound telemetry opted out (`DISABLE_STATISTICS=True`).

---

#### 2. Network Egress Inventory

| Destination / Endpoint | Protocol & Port | Trigger / Mechanism | Payload / Data Serialized |
| :--- | :--- | :--- | :--- |
| `202406.<uuid>.stats.mailu.io` | **DNS** (UDP/TCP 53) | [core/admin/mailu/manage.py:42](file:///Users/pavkry/Documents/_projects/git/hub/techiknow/Mailu/core/admin/mailu/manage.py#L42) (`advertise` via `start.py`) | **Installation Telemetry:** Persistent instance UUID (generated and saved to `/data/instance`) sent via DNS lookup query unless `DISABLE_STATISTICS=True`. |
| `api.pwnedpasswords.com` | **HTTPS** (TCP 443) | [core/admin/assets/assets/app.js:22](file:///Users/pavkry/Documents/_projects/git/hub/techiknow/Mailu/core/admin/assets/assets/app.js#L22) (`hibpCheck`) | **Password Hash Prefix:** First 5 hex chars of SHA-1 hash of user-input password (k-anonymity check) with `Add-Padding: true`. |
| `acme-v02.api.letsencrypt.org` | **HTTPS** (TCP 443) | [core/nginx/letsencrypt.py:262](file:///Users/pavkry/Documents/_projects/git/hub/techiknow/Mailu/core/nginx/letsencrypt.py#L262) (`certbot`) | **ACME Protocol:** Hostnames (`HOSTNAMES`), postmaster email (`POSTMASTER`), and ACME challenge tokens. Triggered only when `TLS_FLAVOR=letsencrypt`. |
| `http://<configured-hostnames>/.well-known/acme-challenge/*` | **HTTP** (TCP 80) | [core/nginx/letsencrypt.py:114](file:///Users/pavkry/Documents/_projects/git/hub/techiknow/Mailu/core/nginx/letsencrypt.py#L114) (`reachable_hostnames`) | **Local HTTP-01 Reachability Probe:** Sends challenge tokens to local addresses and configured hostnames prior to Let's Encrypt validation. |
| Upstream Git & Release CDNs (Build Phase) | **HTTPS** (TCP 443) | [core/base/Dockerfile:51](file:///Users/pavkry/Documents/_projects/git/hub/techiknow/Mailu/core/base/Dockerfile#L51), [webmails/Dockerfile:36-62](file:///Users/pavkry/Documents/_projects/git/hub/techiknow/Mailu/webmails/Dockerfile#L36-L62), [core/oletools/Dockerfile:9](file:///Users/pavkry/Documents/_projects/git/hub/techiknow/Mailu/core/oletools/Dockerfile#L9) | **Tarball/Asset Downloads:** Snuffleupagus, Roundcube, Snappymail, CardDAV, Olefy. Roundcube and Snappymail are GPG-verified; Olefy is SHA-256 verified; Snuffleupagus and CardDAV are unhashed tarballs. |
| `internic.net` (Build Phase) | **HTTPS** (TCP 443) | [optional/unbound/Dockerfile:11](file:///Users/pavkry/Documents/_projects/git/hub/techiknow/Mailu/optional/unbound/Dockerfile#L11) | **DNS Root Hints:** `https://www.internic.net/domain/named.cache` fetched during unbound build. |
| `example.org` | **DNS** (UDP/TCP 53) | [core/admin/start.py:65](file:///Users/pavkry/Documents/_projects/git/hub/techiknow/Mailu/core/admin/start.py#L65) (`test_DNS`) | **DNSSEC Probe:** Resolves `example.org` with DNSSEC OK (`DO`) flag to verify the resolver performs DNSSEC validation. |
| External POP3/IMAP Mail Hosts | **TCP** (Configured POP3/IMAP ports) | [optional/fetchmail/fetchmail.py:60](file:///Users/pavkry/Documents/_projects/git/hub/techiknow/Mailu/optional/fetchmail/fetchmail.py#L60) | **Mail Retrieval:** User credentials passed to configured remote mail servers if Fetchmail service is configured. |
| External SMTP Destination MXs | **SMTP/STARTTLS** (TCP 25) | [core/postfix/start.py](file:///Users/pavkry/Documents/_projects/git/hub/techiknow/Mailu/core/postfix/start.py) | **Outbound Mail Delivery:** Direct SMTP delivery to recipient MX hosts or configured upstream `RELAYHOST`. |

---

#### 3. High-Severity & Supply-Chain Findings Table

| Severity | Audit Vector | File & Line | Code Snippet / Mechanism | Exploitation / Risk Analysis |
| :--- | :--- | :--- | :--- | :--- |
| **MEDIUM** | Dynamic Code Exec / Command Injection | [core/admin/start.py:27](file:///Users/pavkry/Documents/_projects/git/hub/techiknow/Mailu/core/admin/start.py#L27) | `os.system("flask mailu admin %s %s '%s' --mode %s" % (account, domain, password, mode))` | Unsanitized shell interpolation. If `INITIAL_ADMIN_PW` or `INITIAL_ADMIN_ACCOUNT` contains single quotes (`'`) or shell substitutions (`$(...)`), arbitrary commands are executed inside the container under the `mailu` user. |
| **MEDIUM** | Supply Chain / Unpinned Assets | [core/admin/assets/package.json:17-29](file:///Users/pavkry/Documents/_projects/git/hub/techiknow/Mailu/core/admin/assets/package.json#L17-L29), [core/admin/assets/Dockerfile:14](file:///Users/pavkry/Documents/_projects/git/hub/techiknow/Mailu/core/admin/assets/Dockerfile#L14) | `npm install --no-audit --no-fund` without `package-lock.json` | Webpack build uses caret ranges (`^`) with no lockfile committed in repository. Vulnerable to upstream npm registry compromises or malicious sub-dependencies during image builds. |
| **MEDIUM** | Supply Chain / Unverified Fetch | [core/base/Dockerfile:67](file:///Users/pavkry/Documents/_projects/git/hub/techiknow/Mailu/core/base/Dockerfile#L67), [webmails/Dockerfile:45](file:///Users/pavkry/Documents/_projects/git/hub/techiknow/Mailu/webmails/Dockerfile#L45) | `curl -sL ${SNUFFLEUPAGUS_URL} \| tar xz`<br>`curl -sL ${CARDDAV_URL} \| tar xz` | Remote archives for Snuffleupagus and RcmCarddav are extracted directly from GitHub releases without cryptographic signature or sha256 checksum validation. |
| **MEDIUM** | Telemetry / Tracking | [core/admin/mailu/manage.py:42](file:///Users/pavkry/Documents/_projects/git/hub/techiknow/Mailu/core/admin/mailu/manage.py#L42), [core/admin/mailu/configuration.py:35](file:///Users/pavkry/Documents/_projects/git/hub/techiknow/Mailu/core/admin/mailu/configuration.py#L35) | `socket.gethostbyname(app.config['STATS_ENDPOINT'].format(instance_id))` | Active beaconing enabled by default (`DISABLE_STATISTICS: False`). Transmits deployment instance UUID to Mailu maintainers via DNS query on every admin boot. |
| **LOW** | Obfuscation / Sandboxing Evasion | [core/admin/start.py:30-36](file:///Users/pavkry/Documents/_projects/git/hub/techiknow/Mailu/core/admin/start.py#L30-L36) | `codecs.decode('/.qbpxrerai', 'rot13')`<br>`codecs.decode('V_XABJ_ZL_FRGHC...', 'rot13')` | Obfuscates strings `/.dockerenv` and bypass environment variables via ROT-13. Forces an infinite sleep loop if run outside Docker or Helm. |
| **LOW** | Host Fingerprinting | [setup/server.py:46-53](file:///Users/pavkry/Documents/_projects/git/hub/techiknow/Mailu/setup/server.py#L46-L53) | `eui64 = uuid.getnode() >> 24 << 48 \| ...` | Ingests the host machine's hardware MAC address via `uuid.getnode()` to calculate an RFC 4193 ULA IPv6 prefix for Docker Compose networking. |

---

#### 4. Filesystem & System Footprint

* **Paths Modified Outside Repository Root:**
  * **In Container Runtime:** Writes strictly to designated container directories: `/data` (SQLite databases, session state, instance ID), `/dkim` (generated private keys), `/mail` (Maildir mailbox trees), `/certs` (TLS keys/certificates), `/overrides` (runtime configs), `/run` and `/dev/shm` (ephemeral sockets, PIDs, and IPC).
  * **On Host Machine:** Zero host filesystem modifications occur when run as intended through Docker Compose, except within the user-specified root storage directory defined by `ROOT` (e.g., `./mailu` or `/mailu`). Direct bare-metal execution on the host machine attempts to `chown` root-level `/mail`, `/dkim`, `/data`, and `/conf` paths and will fail unless executed with root privileges.
* **Processes Spawned:**
  * Daemons: `nginx`, `dovecot`, `postfix` (`master`, `cleanup`, `smtpd`, `qmgr`), `rspamd`, `unbound`, `php-fpm84`, `gunicorn`, `certbot`, `fetchmail`.
  * Management & Subprocesses: `flask mailu advertise`, `flask db upgrade`, `flask mailu admin`, `postmap`, `postconf`, `/usr/sbin/unbound-anchor`.
* **Critical Environment Variables Read:**
  * Secrets & Keys: `SECRET_KEY`, `SECRET_KEY_FILE`, `INITIAL_ADMIN_PW`, `DB_PW`, `ROUNDCUBE_DB_PW`.
  * Network & Configuration: `DOMAIN`, `HOSTNAMES`, `SUBNET`, `SUBNET6`, `BIND_ADDRESS4`, `BIND_ADDRESS6`, `DISABLE_STATISTICS`, `TLS_FLAVOR`, `RELAYNETS`, `RELAYHOST`.

---

#### 5. Runtime Isolation Prescription

> [!CAUTION]
> **DO NOT RUN BARE-METAL ON HOST:** The codebase cannot and should not be executed directly on macOS or bare-metal host Linux. It requires Linux namespaces, Linux procfs (`/proc/cpuinfo`, `/proc/version`), POSIX privilege separation (`setuid`), and container-specific filesystem hierarchies.

To run or evaluate this codebase locally with maximum security and zero host leakage, deploy via rootless Docker or Podman with:
1. All default Linux capabilities dropped (`--cap-drop=ALL`).
2. Read-only root container filesystems where possible.
3. Telemetry explicitly disabled (`DISABLE_STATISTICS=True`).
4. Strict local interface binding (`127.0.0.1` and `::1`).

#### Minimal Safe Docker Compose Block

```yaml
# Safe local evaluation sandbox
services:
  admin:
    image: ghcr.io/mailu/admin:master
    restart: "no"
    read_only: false
    security_opt:
      - no-new-privileges:true
    cap_drop:
      - ALL
    cap_add:
      - CHOWN
      - SETUID
      - SETGID
    environment:
      - SECRET_KEY=0123456789abcdef0123456789abcdef
      - DOMAIN=local.test
      - HOSTNAMES=mail.local.test
      - DISABLE_STATISTICS=True
      - TLS_FLAVOR=notls
      - BIND_ADDRESS4=127.0.0.1
      - BIND_ADDRESS6=::1
      - SUBNET=172.28.0.0/24
      - LOG_LEVEL=WARNING
    ports:
      - "127.0.0.1:8080:8080"
    volumes:
      - "./sandbox_data:/data"
      - "./sandbox_dkim:/dkim"
    networks:
      - sandbox_net

networks:
  sandbox_net:
    driver: bridge
    internal: false
```