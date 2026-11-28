# Security Policy

## Reporting a Vulnerability

Please **do not** open a public GitHub issue for security vulnerabilities.

Report vulnerabilities privately through GitHub Security Advisories:
`https://github.com/nidhal-ferjani/cryptographic-proof-attachment-standard/security/advisories/new`

Include:

1. A description of the issue and its impact.
2. Steps to reproduce (a minimal Foundry test is ideal).
3. Your suggested remediation, if any.

We aim to acknowledge within **48 hours** and to ship a fix or coordinated
disclosure plan within **7 days** for high/critical severities.

## Scope

In scope:

- Anything under `contracts/` in the latest tag.
- Anything that contradicts the normative spec in `EIP-XXXX.md`.

Out of scope:

- Issues in dependencies (`forge-std`, OpenZeppelin) — report upstream.
- Gas optimizations without a security impact.
- Theoretical issues without a concrete exploit path.

## Threat model summary

The reference implementation defends against:

- DoS via dependency arrays (hard cap `MAX_DEPENDENCIES = 16`).
- DoS via oversized metadata (per-implementation cap `MAX_METADATA_LEN()`, MUST `>= 256`, MUST be immutable post-deployment; reference impl chooses 16384 to support inline state / MPT / ZK proofs).
- Self-reference cycles (deterministic `proofId` + direct check).
- Unauthorized `FLAG_VERIFIED` setting (per-`assetId` verifier role gating).
- Unauthorized `FLAG_FLAGGED` griefing (separated per-`assetId` challenger / owner gating for raising; owner-only clearing).
- Multi-role flag race conditions (atomic disjoint `setMask` / `clearMask` updates with overlap revert and default rejection of unsupported bits `2..255`).
- Nonce front-running on off-chain `proofId` precomputation (per-`(assetId, submitter)` monotonic `submitterNonce`).
- Cross-context `assetId` collisions (domain-separated `proofId` derivation).

Transitive dependency cycles are **not** prevented on-chain; applications MUST
validate acyclicity off-chain before submission (see spec, Security
Considerations § Cycle prevention).
