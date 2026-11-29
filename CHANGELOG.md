# Changelog

All notable changes to the reference implementation are documented here.
The specification itself is versioned in `ERC-8524.md`.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [draft-v0.3.0] - 2026-11-29

Official sequential ERC number **`ERC-8524`** assigned on `ethereum/ERCs#2238`.

### Changed
- Renamed specification file `EIP-XXXX.md` to `ERC-8524.md` and Solidity interface `contracts/interfaces/IERCXXXX.sol` (`IERCXXXX`) to `contracts/interfaces/IERC8524.sol` (`IERC8524`).
- Updated `eip: 8524` and canonical Ethereum Magicians `discussions-to` URL (`erc-8524-cryptographic-proof-attachment/30541`).
- ERC-165 interface ID remains unchanged at **`0x1d613507`** (interface name does not affect ABI selectors).

## [draft-v0.2.0] - 2026-11-28

Revision addressing community peer review on Ethereum Magicians (`#30541`) and `ethereum/ERCs#2238`.

### Changed
- **`IERCXXXX.setProofFlags` switched to disjoint masks (`setMask, clearMask`)** — replaces whole-word `setProofFlags(bytes32, uint256)` with `setProofFlags(bytes32 proofId, uint256 setMask, uint256 clearMask)` (`newFlags = (oldFlags | setMask) & ~clearMask`), reverting `ConflictingFlagMasks()` when `(setMask & clearMask) != 0` and eliminating multi-role verifier/challenger race conditions. ERC-165 interface ID updated from `0x7118c651` to `0x1d613507`.
- **Per-`(assetId, submitter)` `attachNonce`** — `ProofRegistry` now derives `proofId` using `submitterNonce[assetId][msg.sender]` (initialized to `0`, incremented atomically on successful attach, unchanged on revert), preventing third-party front-running of same-block precomputed dependencies.
- **Separated challenger role for `FLAG_FLAGGED`** — `ProofRegistry` introduces `isChallenger[assetId][addr]` (`setChallenger`) so raising `FLAG_FLAGGED` requires challenger or owner authorization (verifiers are not challengers by default; clearing stays owner-only).
- **Explicit unsupported-bit policy (`2..255`)** — base `ProofRegistry` reverts `UnsupportedFlagBit()` on any bit in `2..255` and exposes an overridable `_authorizeCustomFlags` hook for extensions.

### Added
- Adversarial unit and 10k-run fuzz tests covering nonce front-running, `FLAG_FLAGGED` griefing and role separation, concurrent disjoint-mask commutativity in both execution orders, overlapping masks, unauthorized vs authorized no-ops, unsupported bits `2..255`, and custom extension hooks.

## [draft-v0.1.0] - 2026-11-27

Initial public draft snapshot of the Cryptographic Proof Attachment Standard (`EIP-XXXX.md`) and MIT reference implementation.

### Added
- Normative ERC draft specification (`EIP-XXXX.md`, CC0-1.0) and minimal 7-function interface (`contracts/interfaces/IERCXXXX.sol`, ERC-165 ID `0x7118c651`).
- B-hybrid metadata layout (`metadataHash`, word-aligned `metadataHead` of 0/32/64/96 bytes, `uint16 metadataLen` in storage; full `metadata` emitted in `ProofAttached`).
- Per-implementation immutable `MAX_METADATA_LEN()` view (`>= 256` and `<= 65535`; reference implementation sets `16_384`).
- Deterministic `proofId` derivation with pre-commit `attachNonce = getProofCount(assetId)` and pure `proofExists(dep) == true` DAG validation (`MAX_DEPENDENCIES = 16`).
- MIT reference registry (`contracts/core/ProofRegistry.sol`) with per-`assetId` verifier gating for `FLAG_VERIFIED`, open raising / owner-only clearing for `FLAG_FLAGGED`, owner-only control of custom bits `2..255`, and no-op early return on unchanged flags.
- Merkle-batching extension (`contracts/extensions/ProofRegistryMerkle.sol`) with unit and end-to-end tests (`test/ProofRegistryMerkle.t.sol`).
- Worked NFT provenance example (`contracts/examples/NFTAuthenticity.sol` and `test/examples/NFTAuthenticity.t.sol`).
- Full Foundry test suite: 9 mandatory spec compliance cases (`test/ProofRegistry.t.sol`), fuzz suite (`test/ProofRegistry.fuzz.t.sol`), and CI-enforced gas benchmark snapshot (`test/ProofRegistry.gas.t.sol`).
- Integration guide (`docs/INTEGRATION.md`), worked examples (`docs/EXAMPLES.md`), and FAQ (`specification/FAQ.md`).
