# kite-snapshots

> [!WARNING]
> **Retired.** Kite no longer publishes public mainnet snapshots. The last
> file expires from `snapshots.gokite.ai` on 2026-12-20, and after that the
> links below return 404. To run a node, follow
> [Mainnet Node Operations](https://docs.gokite.ai/kite-chain/7-kite-node/mainnet-node-operations):
> a new node syncs from the network on its own.

Public snapshots of the Kite mainnet chain data. Use them to bootstrap a
Kite node in minutes instead of the ~40 minutes a cold sync would take.

Snapshots are published at:
**`https://snapshots.gokite.ai/mainnet/`**

## Quick start

```bash
LATEST=$(curl -sS https://snapshots.gokite.ai/mainnet/latest)
curl -LO "https://snapshots.gokite.ai/mainnet/${LATEST}"
curl -LO "https://snapshots.gokite.ai/mainnet/${LATEST}.sha256"
sha256sum -c "${LATEST}.sha256"
tar --zstd -xf "${LATEST}"
# ./data/db and ./data/chainData are now ready — point your node at ./data
```

That's the whole flow. The rest of this README explains each step, upgrade
procedure, and edge cases.

## Tools you need

These tools are required to download and unpack a snapshot (not to run a
node — that's your node setup's concern):

- `curl`
- `sha256sum` (Linux: from `coreutils`; macOS: `brew install coreutils`)
- `tar` 1.31+ (for `--zstd`), or older tar + a standalone `zstd` binary

Install on Ubuntu / Debian: `sudo apt install -y curl coreutils zstd tar`.

## What's in the snapshot

Each snapshot is a zstd-compressed tarball containing:

- `data/db/` — avalanchego's shared leveldb (most of the size; P-Chain
  consensus state and other primary-network essentials)
- `data/chainData/` — per-chain state (Primary Network placeholder +
  Kite subnet EVM state)

**Deliberately NOT included:**

- `data/staking/` — the node's identity (TLS cert and BLS signer key). If
  it were shared, every downloader would run with the same NodeID and be
  banned. On first start avalanchego generates fresh ones for you.
- `data/logs/` — not useful to downloaders
- `data/process.json` — runtime-only file

Naming: `kite-mainnet-YYYYMMDD.tar.zst` (UTC date) plus a companion
`.sha256`. The `latest` file is a one-line pointer to the current filename.

## 1. Download + verify

```bash
LATEST=$(curl -sS https://snapshots.gokite.ai/mainnet/latest)
echo "latest = $LATEST"

curl -LO "https://snapshots.gokite.ai/mainnet/${LATEST}"
curl -LO "https://snapshots.gokite.ai/mainnet/${LATEST}.sha256"

sha256sum -c "${LATEST}.sha256"
# expected: kite-mainnet-YYYYMMDD.tar.zst: OK
```

Resumable on a flaky connection: `curl -C - -LO ...`.

Snapshots are retained in S3 for **90 days** (auto-expired by lifecycle
rule). Dated filenames are immutable; pin a specific one if you want
reproducibility.

## 2. Extract

```bash
mkdir -p data
tar --zstd -xf "${LATEST}"
```

Fallback for old `tar` (<1.31 doesn't know `--zstd`):

```bash
zstd -dc "${LATEST}" | tar -xf -
```

After extract you can remove the tarball: `rm "${LATEST}"`.

## 3. Start your node

Point your node at the extracted `data/` directory. Exactly how depends on
your stack:

- In avalanchego CLI: `--data-dir=./data`
- In an env-driven image: `AVAGO_DATA_DIR=/data` plus a volume mount
- In a compose/k8s setup: replace the existing data volume

The exact environment variables, image tag, tracked subnet ID, and plugin
ID that a Kite mainnet node needs are captured in this repo's
`docker-compose.yml` + `config/config.json` — copy the bits you need.

### Reference Docker Compose setup (optional, for verification)

If you want a minimal working setup to verify the snapshot end-to-end, this
repo ships one:

```bash
git clone git@github.com:gokite-ai/kite-snapshots.git
cd kite-snapshots
# run steps 1 + 2 above to produce ./data
docker compose up -d
docker logs -f gokite-mainnet
```

Requires Docker with the Compose plugin, and port `9651/tcp` reachable from
the public internet (direct public IP or a forward). The node will catch up
to the chain head within a minute or two of starting.

**If you use a different stack to run nodes** (Kubernetes, bare avalanchego,
Nomad, etc.), treat `docker-compose.yml` / `config/config.json` /
`healthcheck.sh` in this repo as a reference for the required configuration
and adapt them into your own deployment.

## Upgrading to a newer snapshot

Snapshots are refreshed on a regular cadence. To move without losing your NodeID:

```bash
# 1. stop node, preserve staking/
docker compose down                                    # or however you stop it
cp -r data/staking /tmp/staking-backup-$(date +%Y%m%d)

# 2. wipe chain state only (keep staking/)
rm -rf data/db data/chainData data/logs data/process.json

# 3. pull + verify + extract the new snapshot
LATEST=$(curl -sS https://snapshots.gokite.ai/mainnet/latest)
curl -LO "https://snapshots.gokite.ai/mainnet/${LATEST}"
curl -LO "https://snapshots.gokite.ai/mainnet/${LATEST}.sha256"
sha256sum -c "${LATEST}.sha256"
tar --zstd -xf "${LATEST}"

# 4. start
docker compose up -d
```

## Backup your node identity

After the first successful start the following files exist under
`data/staking/`:

```
data/staking/staker.key
data/staking/staker.crt
data/staking/signer.key
```

**Copy them to secure storage.** They are your NodeID; losing them means
losing it (and any validator registrations tied to it).

## Troubleshooting

### `sha256sum -c` fails

Truncated or corrupted download. Delete and re-fetch:

```bash
rm -f "${LATEST}"
curl -LO "https://snapshots.gokite.ai/mainnet/${LATEST}"
sha256sum -c "${LATEST}.sha256"
```

### `tar: Unrecognized archive format`

Old `tar` without `--zstd`. Use the two-step fallback:

```bash
zstd -dc "${LATEST}" | tar -xf -
```

### RPC returns `bootstrapping` or 503 for a while after start

Expected. A snapshot can lag the current chain head; the node catches
that gap before the subnet RPC goes live — usually under a minute.

### Permission denied reading `./data` after extract

Usually a leftover from an earlier run where a container wrote root-owned
files into `./data`. Fix:

```bash
sudo chown -R $(id -u):$(id -g) ./data
```

Or re-extract fresh into an empty directory.

### Where is the subnet's EVM RPC?

Kite's chain ID on the subnet is
`3USaEfTcoUhHxpKXvpAG916UKCUEyjrtkg2hBArBG3JyDP7my`. The EVM RPC lives at:

```
http://<node-host>:9650/ext/bc/3USaEfTcoUhHxpKXvpAG916UKCUEyjrtkg2hBArBG3JyDP7my/rpc
```

Public equivalent for comparison: `https://rpc.gokite.ai`.
