// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {ProofRegistry} from "../contracts/core/ProofRegistry.sol";

contract ProofRegistryFuzzTest is Test {
    ProofRegistry internal reg;
    address internal constant OWNER = address(0xA11CE);
    address internal constant VERIFIER = address(0xCAFE);
    address internal constant CHALLENGER = address(0xC4A1);
    bytes32 internal constant ASSET = keccak256("fuzz/asset");

    function setUp() public {
        reg = new ProofRegistry(OWNER);
        vm.startPrank(OWNER);
        reg.setVerifier(ASSET, VERIFIER, true);
        reg.setChallenger(ASSET, CHALLENGER, true);
        vm.stopPrank();
    }

    /// @notice `attachProof` never accepts more than MAX_DEPENDENCIES; n ≤ 16 succeeds.
    function testFuzz_DepsCap(uint8 n) public {
        n = uint8(bound(n, 0, 32));
        bytes32[] memory deps = new bytes32[](n);
        if (n > reg.MAX_DEPENDENCIES()) {
            vm.expectRevert(ProofRegistry.DepsExceedMax.selector);
            reg.attachProof(keccak256("a"), keccak256("h"), "", deps);
            return;
        }
        bytes32[] memory none = new bytes32[](0);
        for (uint256 i; i < n; ++i) {
            deps[i] = reg.attachProof(keccak256(abi.encode("seed", i)), keccak256(abi.encode(i)), "", none);
        }
        bytes32 pid = reg.attachProof(keccak256("a"), keccak256("h"), "", deps);
        assertTrue(reg.proofExists(pid));
        (,,,,,,, bytes32[] memory stored,) = reg.getProof(pid);
        assertEq(stored.length, n);
    }

    /// @notice `attachProof` rejects oversize metadata (above the implementation cap).
    function testFuzz_MetadataCap(uint32 over) public {
        uint256 cap = reg.MAX_METADATA_LEN();
        uint256 len = cap + 1 + bound(uint256(over), 0, 4096);
        bytes memory big = new bytes(len);
        bytes32[] memory none = new bytes32[](0);
        vm.expectRevert(ProofRegistry.MetadataTooLong.selector);
        reg.attachProof(keccak256("a"), keccak256("h"), big, none);
    }

    /// @notice Two distinct submitters cannot collide on `proofId`.
    function testFuzz_ProofIdNonCollision(address a, address b, bytes32 assetId, bytes32 hash_) public {
        vm.assume(a != address(0) && b != address(0) && a != b);
        bytes32[] memory none = new bytes32[](0);

        vm.prank(a);
        bytes32 pa = reg.attachProof(assetId, hash_, "", none);
        vm.prank(b);
        bytes32 pb = reg.attachProof(assetId, hash_, "", none);
        assertTrue(pa != pb);
    }

    /// @notice `getProofCount` is monotonic in attachments.
    function testFuzz_GetProofCountMonotonic(uint8 n, bytes32 assetId) public {
        n = uint8(bound(n, 1, 20));
        bytes32[] memory none = new bytes32[](0);
        for (uint256 i; i < n; ++i) {
            reg.attachProof(assetId, keccak256(abi.encode(i)), "", none);
        }
        assertEq(reg.getProofCount(assetId), n);
    }

    /// @notice Stored head length is always in {0, 32, 64, 96} and never exceeds payload length.
    function testFuzz_MetadataHeadWordAligned(bytes calldata metadata) public {
        vm.assume(metadata.length <= reg.MAX_METADATA_LEN());
        bytes32[] memory none = new bytes32[](0);
        bytes32 pid = reg.attachProof(keccak256("a"), keccak256("h"), metadata, none);
        (,,, bytes32 mh, bytes memory head, uint16 mlen,,,) = reg.getProof(pid);
        assertEq(mh, keccak256(metadata));
        assertEq(mlen, uint16(metadata.length));
        assertTrue(head.length == 0 || head.length == 32 || head.length == 64 || head.length == 96);
        assertLe(head.length, metadata.length);
        if (head.length > 0) {
            assertEq(head, metadata[0:head.length]);
        }
    }

    /// @notice Any overlapping bits between `setMask` and `clearMask` always revert.
    function testFuzz_ConflictingMasksAlwaysRevert(uint256 setMask, uint256 clearMask) public {
        vm.assume((setMask & clearMask) != 0);
        bytes32[] memory none = new bytes32[](0);
        bytes32 pid = reg.attachProof(ASSET, keccak256("overlap"), "", none);

        vm.prank(OWNER);
        vm.expectRevert(ProofRegistry.ConflictingFlagMasks.selector);
        reg.setProofFlags(pid, setMask, clearMask);
    }

    /// @notice Any unsupported bit in 2..255 always reverts on base `ProofRegistry`, even for owner.
    function testFuzz_UnsupportedBitsAlwaysRevert(uint256 rawSet, uint256 rawClear) public {
        // Construct arbitrary disjoint masks deterministically (zero assume rejections).
        // Strip FLAG_VERIFIED (bit 1) so owner auth passes and we specifically hit UnsupportedFlagBit.
        uint256 setMask = rawSet & ~uint256(2);
        uint256 clearMask = (rawClear & ~setMask) & ~uint256(2);
        if (((setMask | clearMask) & ~uint256(3)) == 0) {
            setMask |= (1 << 2);
        }

        bytes32[] memory none = new bytes32[](0);
        bytes32 pid = reg.attachProof(ASSET, keccak256("unsupported"), "", none);

        vm.prank(OWNER);
        vm.expectRevert(ProofRegistry.UnsupportedFlagBit.selector);
        reg.setProofFlags(pid, setMask, clearMask);
    }

    /// @notice Disjoint verifier (`FLAG_VERIFIED`) and challenger (`FLAG_FLAGGED`) calls commute in both orders.
    function testFuzz_DisjointVerifierAndChallengerCommute(bool flagFirst) public {
        bytes32[] memory none = new bytes32[](0);
        bytes32 pid = reg.attachProof(ASSET, keccak256("commute"), "", none);

        uint256 verifiedFlag = reg.FLAG_VERIFIED();
        uint256 flaggedFlag = reg.FLAG_FLAGGED();

        if (flagFirst) {
            vm.prank(CHALLENGER);
            reg.setProofFlags(pid, flaggedFlag, 0);
            vm.prank(VERIFIER);
            reg.setProofFlags(pid, verifiedFlag, 0);
        } else {
            vm.prank(VERIFIER);
            reg.setProofFlags(pid, verifiedFlag, 0);
            vm.prank(CHALLENGER);
            reg.setProofFlags(pid, flaggedFlag, 0);
        }

        (,,,,,,,, uint256 finalFlags) = reg.getProof(pid);
        assertEq(finalFlags, verifiedFlag | flaggedFlag);
    }
}
