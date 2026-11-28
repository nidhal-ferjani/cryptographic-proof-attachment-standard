# Changelog

All notable changes to the reference implementation are documented here.
The specification itself is versioned in `EIP-XXXX.md`.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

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
