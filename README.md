# ERC-8524: Cryptographic Proof Attachment

[![CI](https://github.com/nidhal-ferjani/cryptographic-proof-attachment-standard/actions/workflows/ci.yml/badge.svg)](./.github/workflows/ci.yml)
[![Lint](https://github.com/nidhal-ferjani/cryptographic-proof-attachment-standard/actions/workflows/lint.yml/badge.svg)](./.github/workflows/lint.yml)
[![Security](https://github.com/nidhal-ferjani/cryptographic-proof-attachment-standard/actions/workflows/security.yml/badge.svg)](./.github/workflows/security.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](./LICENSE)
[![Spec: CC0](https://img.shields.io/badge/spec-CC0--1.0-lightgrey.svg)](./LICENSE-SPEC)

> **ERC-8524** (`status: Draft`, [`ERC-8524.md`](./ERC-8524.md), `IERC8524`,
> ERC-165 `0x1d613507`). Assigned on [`ethereum/ERCs#2238`](https://github.com/ethereum/ERCs/pull/2238).
> Snapshot tag: **`draft-v0.3.1`** (working draft on `main`).
>
> This repository hosts the CC0-1.0 draft specification and a MIT reference
> registry implementation.

> A minimal, composable interface for attaching cryptographic proofs to
> arbitrary on-chain assets through bounded DAG dependencies.

---

## TL;DR

```solidity
bytes32 proofId = registry.attachProof(
    assetId,        // bytes32 — domain-separated asset identifier
    proofHash,      // bytes32 — keccak256 of off-chain proof bytes
    metadata,       // bytes   — pointer or inline payload, ≤ MAX_METADATA_LEN()
    dependencies    // bytes32[] — ≤ 16 prerequisite proofIds
);
```

A single ABI to attach, look up and compose proofs across NFTs, L2 blocks,
credentials, supply-chain assets, and any other identifier you can hash into a
`bytes32`. Wallets, indexers and explorers can target one interface instead of
a per-domain matrix.

## Architecture

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="./assets/proof-registry-architecture-dark.svg">
  <img alt="ProofRegistry architecture" src="./assets/proof-registry-architecture-light.svg">
</picture>

The registry is the **only** contract on the critical path. Off-chain
storage carries the heavy bytes; on-chain storage carries only the
commitment, the dependency edges, and the flag bitfield.

## Composable proof DAG

Each proof MAY depend on up to **16** prerequisite proofs. Larger sets
compose by attaching a Merkle-root proof (a normal proof whose `proofHash`
is the Merkle root) and passing its `proofId` as a single dependency.

```mermaid
graph TD
    A["Course #1<br/>proofId 0xA1…"] --> D["Diploma<br/>proofId 0xDD…"]
    B["Course #2<br/>proofId 0xB2…"] --> D
    C["Course #3<br/>proofId 0xC3…"] --> D
    M["Merkle-root proof<br/>of 50 internships"] --> D
    D --> X["Employer<br/>verification dApp"]

    classDef leaf fill:#0f766e,stroke:#5eead4,color:#ecfeff
    classDef merkle fill:#7c3aed,stroke:#c4b5fd,color:#f5f3ff
    classDef root fill:#b45309,stroke:#fcd34d,color:#fffbeb
    class A,B,C leaf
    class M merkle
    class D root
    class X leaf
```

If any leaf is later flagged (`FLAG_FLAGGED`), implementations SHOULD
cascade the flag to descendants — see "Cascading `FLAG_FLAGGED`" in the
spec.

## Why another standard?

This standard is **complementary** to attestation frameworks (EAS, Verax,
Sign Protocol), not a replacement:

- Attestations encode "*who said what about whom*".
- ERC-8524 encodes "*which cryptographic artifact is bound to an asset, and
  which other artifacts it depends on*".

The two compose: an ERC-8524 `metadata` payload MAY point to an attestation
UID, and an attestation MAY reference an ERC-8524 `proofId`.

See the full specification → [`ERC-8524.md`](./ERC-8524.md).

## Repository layout

```
cryptographic-proof-attachment-standard/
├── ERC-8524.md           # Normative ERC draft (CC0-1.0)
├── assets/               # Architecture diagrams (dark / light SVG)
├── specification/        # FAQ (non-normative)
├── contracts/
│   ├── interfaces/       # IERC8524.sol (CC0-1.0)
│   ├── core/             # ProofRegistry.sol — MIT reference impl
│   ├── extensions/       # Merkle-batching helper (MIT)
│   └── examples/         # Worked use-case (NFT authenticity) (MIT)
├── test/                 # 9 mandatory spec tests + Merkle + fuzz + gas + example tests
├── script/               # Foundry deploy script
├── docs/                 # Integration guide + extended examples
└── lib/                  # forge-std (v1.16.1) + openzeppelin-contracts (v5.6.1)
```

## Quickstart

```bash
git clone --recurse-submodules https://github.com/nidhal-ferjani/cryptographic-proof-attachment-standard
cd cryptographic-proof-attachment-standard
forge build
forge test -vvv
forge test --gas-report
```

Deploy to a network:

```bash
export PRIVATE_KEY=0x...
export OWNER=0x...                  # optional, defaults to deployer
forge script script/Deploy.s.sol \
  --rpc-url $RPC_URL --broadcast --verify
```

## Reference gas profile

Measured on the reference Solidity implementation, Solc 0.8.24, EVM `cancun`,
optimizer 200 runs. Source of truth: `test/ProofRegistry.gas.t.sol` via
`forge snapshot`.

| Operation | Gas (exact) | Base L2 @ 0.01 gwei |
|---|---|---|
| `attachProof`, 0 deps, 0 B meta | 186,167 | ~$0.0019 |
| `attachProof`, 0 deps, 32 B meta | 228,894 | ~$0.0023 |
| `attachProof`, 4 deps, 64 B meta | 370,696 | ~$0.0037 |
| `attachProof`, 8 deps, 128 B meta | 492,896 | ~$0.0049 |
| `attachProof`, 16 deps, 256 B meta | 692,961 | ~$0.0069 |
| `setProofFlags` — raise `FLAG_FLAGGED` (challenger) | 39,102 | ~$0.00039 |
| `setProofFlags` — set `FLAG_VERIFIED` (verifier) | 36,945 | ~$0.00037 |
| `setProofFlags` — clear `FLAG_FLAGGED` (owner) | 6,311 | ~$0.000063 |
| `getProof` (B-hybrid, no body) | 27,100 | view / free |
| `proofExists` | 7,529 | view / free |
| `getAssetProofs` (50 proofs) | 140,182 | view / free |

L2 cost estimate assumes ETH = $3,000, effective gas price = 0.01 gwei (Base/Optimism/Arbitrum
typical). Update ETH price to recompute. Authoritative numbers come from
`forge snapshot --check --match-path test/ProofRegistry.gas.t.sol` in CI — any PR
that regresses a scenario fails automatically. Fuzz tests are not snapshotted.

## Compliance checklist

A conforming implementation MUST pass every test in
[`test/ProofRegistry.t.sol`](./test/ProofRegistry.t.sol). The 9 mandatory cases
mirror the **Test Cases** section of the EIP draft:

1. Happy-path attach (B-hybrid event + `getProof` head/len, not the body)
2. Dependency cap (`> MAX_DEPENDENCIES` reverts)
3. Dependency existence (missing dependency reverts)
4. Direct self-reference reverts
5. Metadata cap (`> MAX_METADATA_LEN()` reverts; equal to cap succeeds; cap MUST be `>= 256` and `<= 65535`)
6. Pagination boundaries
7. Flag authorization & disjoint masks (`FLAG_VERIFIED` verifier-gated, `FLAG_FLAGGED` challenger/resolver-gated, overlapping masks revert, concurrent disjoint masks commute)
8. Non-existent proof reads behave as specified
9. ERC-165 reports the interface (`0x1d613507`)

## Integrations & related work

- **Attestation registries** — see EAS, Verax, Sign Protocol. Compose via
  `metadata` payload pointing to an attestation UID.
- **[ERC-7888](https://eips.ethereum.org/EIPS/eip-7888) Crosschain Broadcaster** —
  remote slot / 32-byte message recovery via pluggable `StateProver`s (including
  MPT and sparse Merkle / ZK state provers). This ERC does **not** specify that
  transport, nor how a foreign binding is recorded on a destination chain.
- **Rollup dispute games** — Optimism `FaultDisputeGame`, Arbitrum
  `ChallengeManager`, zkSync `Verifier`. Each MAY expose a thin ERC-8524
  facade for uniform indexer support.

## Status

Draft (**ERC-8524**). Discussion thread on Ethereum Magicians:
[ERC-8524: Cryptographic Proof Attachment](https://ethereum-magicians.org/t/erc-8524-cryptographic-proof-attachment/30541).  
Ethereum ERCs pull request: [`ethereum/ERCs#2238`](https://github.com/ethereum/ERCs/pull/2238).

## License

EIP process split. SPDX in each file controls if a map and a header disagree.

| Path | License |
|------|---------|
| `ERC-8524.md`, `specification/`, `docs/` | [CC0-1.0](./LICENSE-SPEC) |
| `contracts/interfaces/IERC8524.sol` | [CC0-1.0](./LICENSE-SPEC) |
| `contracts/core/`, `contracts/extensions/`, `contracts/examples/`, `test/`, `script/` | [MIT](./LICENSE) |
| `lib/` | upstream (forge-std, OpenZeppelin) — not relicensed |

See [`NOTICE`](./NOTICE). Copyright holder: **Nidhal Ferjani** and ERC-8524 contributors.

## Acknowledgements

Drafted by Nidhal Ferjani ([@nidhal-ferjani](https://github.com/nidhal-ferjani)).
Draws on lessons from EAS and rollup dispute-game ABIs.
