# ERC-8524 — Frequently Asked Questions

> Non-normative. The authoritative text is [`ERC-8524.md`](../ERC-8524.md).

## Why not just use EAS / Verax / Sign Protocol?

Attestation frameworks encode *who said what about whom*. ERC-8524 encodes
*which cryptographic artifact is bound to an asset, and which other artifacts
it depends on*, with a bounded on-chain DAG and reserved verification flag
semantics consumable by generic indexers. The two are complementary, not
overlapping. See **Rationale → "Why a new standard"** in the EIP.

## Why a hard cap of 16 dependencies?

Bounded SLOAD validation cost (~50k gas worst case) keeps `attachProof`
predictable. For larger dependency sets, compose via a Merkle root passed as
a single dependency. See `contracts/extensions/ProofRegistryMerkle.sol`.

## How big can `metadata` be?

It depends on the implementation. The standard requires:

- Every conforming implementation MUST accept `metadata` up to **at least 256
  bytes** (enough for any standard pointer: IPFS CIDv1 is 36 B, Arweave TX ID
  43 B, attestation UID + short JSON pointer) and **at most 65 535 bytes**
  (`type(uint16).max`, matching `getProof`'s `uint16 metadataLen`).
- It is RECOMMENDED to accept up to **16 384 bytes** so that the registry can
  carry inline state / MPT / ZK proof payloads, not only off-chain pointers.
- The cap is exposed at runtime via `MAX_METADATA_LEN()` and MUST be
  immutable post-deployment (Solidity `constant` or `immutable`).

Why heterogeneous: a fixed 256-byte cap would force registries that legitimately
need to attach and emit an MPT proof (~3 KB), a ZK receipt (~1 KB) or a cross-chain
message proof (~4 KB) to push them off-chain via a pointer — defeating the
purpose of an on-chain proof attachment standard for verifiable state.

DoS is bounded because each implementation publishes an immutable cap and
consumers can refuse to integrate deployments whose cap exceeds their per-call
gas tolerance. The reference implementation in this repo chooses **16 384
bytes**.

## Can the submitter self-mark a proof as `FLAG_VERIFIED`?

No. The spec requires that only an authorized verifier registered for the
proof's `assetId` can set `FLAG_VERIFIED`. An implementation MAY set
`FLAG_VERIFIED` during `attachProof` only if an implementation-controlled
verifier validates the proof inside the same call (and emits
`ProofFlagsUpdated`); the submitter itself is never treated as the authority.
Otherwise the flag carries no cross-implementation meaning.

## Can I detach / revoke a proof?

The standard is append-only by design. Invalidation is done via the flag
bitfield (`FLAG_FLAGGED` and implementation-defined bits 2..255).
Implementations MAY add a `revokeProof` extension; it is not part of the
core interface.

## What does the flag lifecycle look like?

The two reserved bits define four observable states:

```mermaid
stateDiagram-v2
    [*] --> Pending: attachProof
    Pending --> Verified: verifier · setProofFlags(id, FLAG_VERIFIED, 0)
    Pending --> Flagged: challenger/owner · setProofFlags(id, FLAG_FLAGGED, 0)
    Verified --> Disputed: challenger/owner · setProofFlags(id, FLAG_FLAGGED, 0)
    Flagged --> Disputed: verifier · setProofFlags(id, FLAG_VERIFIED, 0)
    Flagged --> Pending: owner · setProofFlags(id, 0, FLAG_FLAGGED)
    Disputed --> Verified: owner · setProofFlags(id, 0, FLAG_FLAGGED)
    Disputed --> Flagged: verifier · setProofFlags(id, 0, FLAG_VERIFIED)

    note right of Pending
        flags == 0
        default after attach
    end note
    note right of Verified
        flags & FLAG_VERIFIED
        only authorized verifier can set/clear
    end note
    note left of Flagged
        flags & FLAG_FLAGGED
        only challenger/owner can RAISE
        only owner (resolver) can CLEAR
    end note
    note left of Disputed
        both bits set simultaneously
        disjoint masks commute in both orders
    end note
```

Bits 2..255 are unsupported by default on base `ProofRegistry` (`SUPPORTED_FLAGS() == 0x03`, reverting `UnsupportedFlagBit`) and can be claimed explicitly by extensions overriding `SUPPORTED_FLAGS()` and `_authorizeCustomFlags`.

## What happens to children when a parent is flagged?

The spec **recommends** cascading `FLAG_FLAGGED` to descendants and lets the
implementation choose eager (during `setProofFlags`) or lazy (on read).
Eager cascade MUST bound traversal depth to defend against pathological
graphs (see Security Considerations § Cycle prevention).

## Are transitive cycles checked on-chain?

Only direct self-reference is mandatory. Transitive cycles are SHOULD —
applications requiring strict acyclicity MUST validate the full DAG
off-chain before submission.

## Does the standard force any specific storage layout?

No. The reference implementation uses simple mappings; implementations are
free to use packed structs, transient storage, ERC-7201 namespaces, etc.,
as long as the external behaviour matches the 9 mandatory test cases.

## Is `proofHash` mandatorily `keccak256`?

No. The spec says SHOULD. SNARK/STARK systems MAY use the natural commitment
of their proving system as long as it is collision-resistant.

## Is this ERC-7888? Does it specify cross-chain storage proofs?

No. [ERC-7888](https://eips.ethereum.org/EIPS/eip-7888) already standardizes
cross-chain storage-slot recovery (Receiver, `StateProver` routes, MPT / SMT
rollup state provers). This ERC is a **local** attach/lookup ABI for proofs bound
to assets. It does not define hop routes or per-chain provers.

Cross-chain *import* of an ERC-8524 binding is **out of scope**. A chain MAY
implement only this ERC. Slot recovery, if any, is ERC-7888 — not this interface.
