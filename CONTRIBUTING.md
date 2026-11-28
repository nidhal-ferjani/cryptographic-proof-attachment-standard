# Contributing to ERC-XXXX

Thanks for taking the time to contribute. This repository hosts the **Draft** ERC-XXXX specification (CC0) and a MIT
reference implementation. Discussions about the standard itself happen on
[Ethereum Magicians](https://ethereum-magicians.org); discussions about the
reference code happen in GitHub Issues and PRs here.

## Scope

| Change type                                  | Where                          |
| -------------------------------------------- | ------------------------------ |
| Edit to the normative spec                   | Open an issue + Magicians post |
| Reference implementation bug / improvement   | PR in this repo                |
| New extension under `contracts/extensions/`  | PR + design discussion issue   |
| New worked example under `contracts/examples`| PR                             |

## Local development

```bash
git clone --recurse-submodules https://github.com/nidhal-ferjani/cryptographic-proof-attachment-standard
cd cryptographic-proof-attachment-standard
forge build
forge test -vv
forge test --gas-report
```

## Coding standards

- Solidity `^0.8.20`, `evm_version = "cancun"`.
- `forge fmt --check` MUST pass.
- `solhint --config .solhint.json "contracts/**/*.sol"` MUST pass.
- Every new public function MUST have NatSpec.
- Every change to `core/` MUST keep the spec tests in `test/ProofRegistry.t.sol` passing.
- Fuzz in CI: `FOUNDRY_PROFILE=ci forge test --match-contract ProofRegistryFuzzTest` (10k runs).
- Gas snapshot in CI: `forge snapshot --check --match-path test/ProofRegistry.gas.t.sol`.

## Commit hygiene

Conventional commits: `feat:`, `fix:`, `docs:`, `test:`, `chore:`.
Squash-merge PRs; the PR title becomes the merge commit subject.

## License

New files follow the same split as [`NOTICE`](./NOTICE):

| Kind | SPDX |
|------|------|
| Spec / Magicians text (`EIP-XXXX.md`, `specification/`, `docs/`) | `CC0-1.0` |
| Standard interface (`contracts/interfaces/`) | `CC0-1.0` |
| Reference impl, extensions, examples, tests, scripts | `MIT` |

Keep all specification files and `IERCXXXX.sol` under `CC0-1.0`, and all reference code under `MIT`. Do not relicense `lib/`.

## Security

Do **not** open public issues for security vulnerabilities. See `SECURITY.md`.
