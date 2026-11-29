# Integration Guide

This guide shows how to integrate ERC-8524 into an existing application
without modifying your token / asset contracts.

## End-to-end flow

```mermaid
sequenceDiagram
    autonumber
    actor S as Submitter
    participant IPFS as Off-chain storage
    participant R as ProofRegistry
    actor V as Authorized verifier
    actor C as Consumer dApp / wallet

    S->>IPFS: upload(proofBytes)
    IPFS-->>S: cid
    S->>S: proofHash = keccak256(proofBytes)
    S->>R: attachProof(assetId, proofHash, cid, deps)
    R-->>R: validate deps · enforce caps · compute proofId
    R-->>S: proofId
    R--)C: ProofAttached event

    V->>R: setProofFlags(proofId, FLAG_VERIFIED, 0)
    R-->>R: check isVerifier[assetId][V]
    R--)C: ProofFlagsUpdated event

    C->>R: getProof(proofId)
    R-->>C: (assetId, submitter, proofHash, metadataHash, metadataHead, metadataLen, ts, deps, flags)
    Note over C: full metadata is in ProofAttached logs, not in getProof
    C->>IPFS: fetch by CID / metadataHash
    IPFS-->>C: proofBytes
    C->>C: assert keccak256(proofBytes) == proofHash
```

The submitter never needs the verifier's signature on-chain; the verifier
role is enforced by the registry through `isVerifier[assetId][...]`. The
consumer can independently re-derive `proofHash` from the bytes fetched
off-chain and confirm integrity without trusting either party.

## 1. Deploy or pick a registry

You can deploy your own `ProofRegistry` per application, or share a public
deployment. There is no global singleton mandated by the spec — registries
identify themselves through their address, which is part of the `proofId`
derivation.

```bash
forge script script/Deploy.s.sol --rpc-url $RPC_URL --broadcast
```

## 2. Define a domain-separated `assetId`

The standard operates on opaque `bytes32` identifiers. Always include a fixed
`bytes32` asset-type tag and domain separator so that neither different contracts
nor different asset types with equal ABI arity can ever collide in a shared
registry.

| Asset type      | Recommended derivation                                                                                           |
| --------------- | ---------------------------------------------------------------------------------------------------------------- |
| ERC-721 / 1155  | `keccak256(abi.encode(keccak256("ERC8524.asset.token"), block.chainid, nftContract, tokenId))`                   |
| L2 block        | `keccak256(abi.encode(keccak256("ERC8524.asset.block"), chainId, blockNumber))`                                  |
| Credential      | `keccak256(abi.encode(keccak256("ERC8524.asset.credential"), block.chainid, issuer, subject, credentialType))`   |
| RWA             | `keccak256(abi.encode(keccak256("ERC8524.asset.rwa"), block.chainid, contractAddress, tokenId, jurisdictionId))` |
| Contract code   | `keccak256(abi.encode(keccak256("ERC8524.asset.contract"), block.chainid, contractAddress))`                     |
| Off-chain doc   | `keccak256(abi.encode(keccak256("ERC8524.asset.doc"), block.chainid, docNamespace, docId))`                      |

## 3. Attach a proof

```solidity
import {IERC8524} from "cryptographic-proof-attachment-standard/contracts/interfaces/IERC8524.sol";

contract MyAttester {
    IERC8524 public immutable registry;
    constructor(IERC8524 r) { registry = r; }

    function publish(bytes32 assetId, bytes calldata proofBytes, bytes calldata ipfsCid)
        external returns (bytes32 proofId)
    {
        bytes32 hash_ = keccak256(proofBytes);
        bytes32[] memory none = new bytes32[](0);
        proofId = registry.attachProof(assetId, hash_, ipfsCid, none);
    }
}
```

## 4. Compose proofs (DAG)

Up to **16 prerequisite proofs** can be passed directly. For larger sets,
build a Merkle tree off-chain, attach a "root" proof whose `proofHash` is
the Merkle root, then pass the root's `proofId` as the single dependency of
your dependent proof. Off-chain consumers verify inclusion with
`ProofRegistryMerkle.verifyInclusion`.

## 5. Verify state from a consumer

```solidity
uint256 constant FLAG_FLAGGED = 1 << 0;
uint256 constant FLAG_VERIFIED = 1 << 1;

(, , bytes32 hash_, , , , , , uint256 flags) = registry.getProof(proofId);
require((flags & FLAG_FLAGGED) == 0, "disputed");
require((flags & FLAG_VERIFIED) != 0, "not yet verified");
hash_; // integrity check against off-chain bytes / ProofAttached.metadata
```

## 6. Off-chain indexing

Index the two events for a complete view:

- `ProofAttached(assetId, proofId, submitter, metadataHash, metadata, dependencies)`
- `ProofFlagsUpdated(proofId, updater, oldFlags, newFlags)`

That's enough to materialize the full DAG and recover the metadata body without
`SLOAD`ing it from `getProof` (B-hybrid).

## 7. Authorization choices

The reference implementation enforces separation of duties across three roles:
- per-`assetId` `isVerifier` controls `FLAG_VERIFIED` (bit 1),
- per-`assetId` `isChallenger` (or `owner`) may raise `FLAG_FLAGGED` (bit 0),
- `owner` (dispute resolver) clears `FLAG_FLAGGED` and manages roles.
Unsupported bits (outside `SUPPORTED_FLAGS()`, which returns `0x03` by default)
revert `UnsupportedFlagBit()`; extensions can claim bits in `2..255` explicitly
by overriding `SUPPORTED_FLAGS()` and `_authorizeCustomFlags`.

Real deployments will typically replace this with:

- a multisig / governance contract as `owner` / dispute resolver,
- a verifier registry and separate challenger / bonded-dispute module keyed by domain,
- optional submitter allow-lists if `attachProof` itself must be gated.

See `contracts/core/ProofRegistry.sol` for the smallest credible reference,
and extend or replace as needed.
