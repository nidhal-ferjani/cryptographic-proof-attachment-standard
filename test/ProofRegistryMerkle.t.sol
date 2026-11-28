// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {ProofRegistryMerkle} from "../contracts/extensions/ProofRegistryMerkle.sol";

/// @notice Tests for the Merkle-batching dependency extension (`ProofRegistryMerkle`).
contract ProofRegistryMerkleTest is Test {
    ProofRegistryMerkle internal reg;
    address internal owner = address(0xA11CE);
    address internal alice = address(0xA1);

    bytes32 internal constant ASSET = keccak256("merkle/asset");

    function setUp() public {
        reg = new ProofRegistryMerkle(owner);
    }

    function _hashPair(bytes32 a, bytes32 b) internal pure returns (bytes32) {
        return a < b ? keccak256(abi.encodePacked(a, b)) : keccak256(abi.encodePacked(b, a));
    }

    function _buildTree(bytes32[] memory leaves)
        internal
        pure
        returns (bytes32 root, bytes32[][] memory layers)
    {
        uint256 count = leaves.length;
        require(count > 0, "empty");

        // Compute number of layers for a binary tree (duplicating odd tail nodes).
        uint256 depth = 1;
        uint256 n = count;
        while (n > 1) {
            n = (n + 1) / 2;
            ++depth;
        }

        layers = new bytes32[][](depth);
        layers[0] = leaves;

        for (uint256 level; level + 1 < depth; ++level) {
            bytes32[] memory prev = layers[level];
            uint256 nextLen = (prev.length + 1) / 2;
            bytes32[] memory next = new bytes32[](nextLen);
            for (uint256 i; i < nextLen; ++i) {
                bytes32 left = prev[i * 2];
                bytes32 right = (i * 2 + 1 < prev.length) ? prev[i * 2 + 1] : left;
                next[i] = _hashPair(left, right);
            }
            layers[level + 1] = next;
        }
        root = layers[depth - 1][0];
    }

    function _getProof(bytes32[][] memory layers, uint256 index)
        internal
        pure
        returns (bytes32[] memory proof)
    {
        uint256 proofLen = layers.length - 1;
        proof = new bytes32[](proofLen);
        uint256 idx = index;
        for (uint256 level; level < proofLen; ++level) {
            bytes32[] memory layer = layers[level];
            uint256 siblingIdx = (idx % 2 == 0) ? idx + 1 : idx - 1;
            proof[level] = siblingIdx < layer.length ? layer[siblingIdx] : layer[idx];
            idx /= 2;
        }
    }

    function test_VerifyInclusion_SingleLeaf() public view {
        bytes32 leaf = keccak256("only-leaf");
        bytes32[] memory emptyProof = new bytes32[](0);

        assertTrue(reg.verifyInclusion(leaf, leaf, emptyProof));
        assertFalse(reg.verifyInclusion(leaf, keccak256("other-leaf"), emptyProof));
    }

    function test_VerifyInclusion_FourLeaves() public view {
        bytes32[] memory leaves = new bytes32[](4);
        for (uint256 i; i < 4; ++i) {
            leaves[i] = keccak256(abi.encode("leaf", i));
        }
        (bytes32 root, bytes32[][] memory layers) = _buildTree(leaves);

        for (uint256 i; i < 4; ++i) {
            bytes32[] memory proof = _getProof(layers, i);
            assertTrue(reg.verifyInclusion(root, leaves[i], proof));
        }

        // Tampered leaf, tampered root, and tampered sibling must all fail.
        bytes32[] memory p0 = _getProof(layers, 0);
        assertFalse(reg.verifyInclusion(root, keccak256("tampered"), p0));
        assertFalse(reg.verifyInclusion(keccak256("wrong-root"), leaves[0], p0));
        p0[0] = keccak256("wrong-sibling");
        assertFalse(reg.verifyInclusion(root, leaves[0], p0));
    }

    function test_AttachViaMerkleRootProof_ExceedingMaxDependencies() public {
        bytes32[] memory none = new bytes32[](0);
        bytes32[] memory leafProofIds = new bytes32[](20);

        for (uint256 i; i < 20; ++i) {
            vm.prank(alice);
            leafProofIds[i] = reg.attachProof(ASSET, keccak256(abi.encode("dep", i)), "", none);
        }

        (bytes32 merkleRoot, bytes32[][] memory layers) = _buildTree(leafProofIds);

        // Attach the Merkle root as a normal proof so `proofExists(rootProofId) == true`.
        vm.prank(alice);
        bytes32 rootProofId = reg.attachProof(ASSET, merkleRoot, "", none);
        assertTrue(reg.proofExists(rootProofId));

        // Dependent proof references only the single root proof (satisfying MAX_DEPENDENCIES = 16).
        bytes32[] memory deps = new bytes32[](1);
        deps[0] = rootProofId;
        vm.prank(alice);
        bytes32 finalProofId = reg.attachProof(ASSET, keccak256("aggregated"), "", deps);
        assertTrue(reg.proofExists(finalProofId));

        // Consumer recovers merkleRoot from `getProof(rootProofId)` and verifies leaf inclusion.
        (,, bytes32 storedRoot,,,,,,) = reg.getProof(rootProofId);
        assertEq(storedRoot, merkleRoot);
        assertTrue(reg.verifyInclusion(storedRoot, leafProofIds[0], _getProof(layers, 0)));
        assertTrue(reg.verifyInclusion(storedRoot, leafProofIds[19], _getProof(layers, 19)));
        assertFalse(reg.verifyInclusion(storedRoot, keccak256("not-in-batch"), _getProof(layers, 0)));
    }
}
