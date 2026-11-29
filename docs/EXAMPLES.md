# Worked Examples

This document collects worked use-cases for ERC-8524. Example 1 ships with a
runnable Solidity contract under `contracts/examples/` and a test under
`test/examples/`; Examples 2–5 are integration blueprints built on the same
`IERC8524` surface.

---

## 1. NFT authenticity / provenance

**Goal:** bind a signed certificate-of-authenticity (and its full chain-of-
custody history) to a specific NFT.

- `assetId = keccak256(abi.encode(keccak256("ERC8524.asset.token"), chainId, nftContract, tokenId))` → safe across markets and asset types.
- `proofHash = keccak256(coaBytes)` where `coaBytes` is the signed COA blob.
- `metadata = ipfsCid` pointing to the COA itself.
- `dependencies = [prevOwnerProofId]` linking each transfer back to the
  previous attestation.

Result: any wallet or marketplace can show the verified provenance graph for
a token by querying a single ERC-8524 registry, regardless of which artist /
gallery created the original attestation.

Reference: [`contracts/examples/NFTAuthenticity.sol`](../contracts/examples/NFTAuthenticity.sol).

---

## 2. Academic credentials (composable)

**Goal:** a diploma is valid iff every constituent course passed.

- `assetId(diploma) = keccak256(abi.encode(keccak256("ERC8524.asset.credential"), chainId, issuer, student, "DIPLOMA"))`
- Per course: `assetId(course_i) = keccak256(abi.encode(keccak256("ERC8524.asset.credential"), chainId, issuer, student, "COURSE", i))`
- Each course attaches an exam-grade proof (`proofHash = keccak256(gradesheet)`).
- The diploma proof passes all `proofId(course_i)` as dependencies (≤16).
- For programs > 16 courses, group courses by semester using Merkle batching.

A verifier (employer's contract / wallet plugin) can check the diploma proof
flags and recursively check FLAG_VERIFIED on every dependency without
inventing a new schema.

---

## 3. Supply-chain traceability

**Goal:** a finished product's provenance is the concatenation of upstream
batch proofs (farm → processor → packager → retailer).

```mermaid
graph LR
    F["Farm<br/>harvest batch #42"] --> P["Processor<br/>cleaning + sorting"]
    P --> K["Packager<br/>vacuum-seal batch"]
    K --> R["Retailer<br/>shelf SKU"]
    R --> Q["Customer scan<br/>QR → proofId"]

    F -. "FLAG_FLAGGED set" .-> X(["Recall"])
    X -. "eager cascade" .-> P
    X -. "eager cascade" .-> K
    X -. "eager cascade" .-> R

    classDef ok fill:#0f766e,stroke:#5eead4,color:#ecfeff
    classDef bad fill:#991b1b,stroke:#fca5a5,color:#fef2f2
    class F,P,K,R,Q ok
    class X bad
```

- Each actor attaches a proof against `assetId(batchId)`.
- Each downstream actor's proof depends on the previous actor's `proofId`.
- Disputes (e.g. recall) are surfaced by setting `FLAG_FLAGGED` on the
  upstream proof and relying on cascade semantics to invalidate the chain.

---

## 4. DeFi audit graph

**Goal:** track which Solidity contracts have a current security audit, and
which derivative protocols inherit a "verified" state from that audit.

- `assetId = keccak256(abi.encode(keccak256("ERC8524.asset.contract"), chainId, contractAddress))`
- `proofHash = keccak256(auditReportPDF)`
- Auditor role is set as the verifier for that `assetId`; only they can set
  `FLAG_VERIFIED`.
- Wallets and aggregators surface a "verified by N auditors" badge by
  counting attached proofs with `FLAG_VERIFIED` set.

---

## 5. Cross-chain message / fault proofs

**Goal:** expose a uniform ABI for proof state across L2 dispute games.

- `assetId = keccak256(abi.encode(keccak256("ERC8524.asset.block"), chainId, blockNumber))` for the disputed block.
- `proofHash` = hash of the fault-proof transcript.
- Wallets and explorers index the same `ProofAttached` /
  `ProofFlagsUpdated` events regardless of whether the underlying rollup is
  Optimism, Arbitrum, zkSync or a new L2.

This does **not** replace per-rollup dispute logic; it provides a standard
read surface on top of it.
