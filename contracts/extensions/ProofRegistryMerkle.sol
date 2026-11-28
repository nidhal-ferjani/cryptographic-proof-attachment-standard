// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ProofRegistry} from "../core/ProofRegistry.sol";

/// @title ProofRegistryMerkle — Optional extension allowing >16 logical dependencies
///        via a Merkle root passed as a single dependency.
/// @notice Off-chain agents build a Merkle tree of N>16 dependency proofIds,
///         attach a "root proof" whose proofHash == merkleRoot, then attach
///         the dependent proof with a single dependency = root proofId.
///         On-chain inclusion verification is exposed via `verifyInclusion`
///         so any consumer can validate that a given proofId is part of the
///         compressed dependency set.
contract ProofRegistryMerkle is ProofRegistry {
    constructor(address initialOwner) ProofRegistry(initialOwner) {}

    /// @notice Verify that `leaf` is included under `root` given `proof`.
    /// @dev Uses sorted-pair hashing, identical to OpenZeppelin's MerkleProof.
    function verifyInclusion(bytes32 root, bytes32 leaf, bytes32[] calldata proof)
        external
        pure
        returns (bool)
    {
        bytes32 computed = leaf;
        for (uint256 i; i < proof.length; ++i) {
            bytes32 p = proof[i];
            computed = computed < p
                ? keccak256(abi.encodePacked(computed, p))
                : keccak256(abi.encodePacked(p, computed));
        }
        return computed == root;
    }
}
