// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {ProofRegistry} from "../contracts/core/ProofRegistry.sol";
import {IERCXXXX} from "../contracts/interfaces/IERCXXXX.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";

/// @notice Covers the 9 mandatory test cases in EIP-XXXX, plus B-hybrid head alignment.
contract ProofRegistryTest is Test {
    ProofRegistry internal reg;
    address internal owner = address(0xA11CE);
    address internal alice = address(0xA1);
    address internal bob = address(0xB0);
    address internal verifier = address(0xCAFE);

    bytes32 internal constant ASSET = keccak256("asset/1");
    bytes4 internal constant IERCXXXX_ID = 0x7118c651;

    event ProofAttached(
        bytes32 indexed assetId,
        bytes32 indexed proofId,
        address indexed submitter,
        bytes32 metadataHash,
        bytes metadata,
        bytes32[] dependencies
    );
    event ProofFlagsUpdated(
        bytes32 indexed proofId, address indexed updater, uint256 oldFlags, uint256 newFlags
    );

    function test_Constructor_RevertsOnZeroOwner() public {
        vm.expectRevert(ProofRegistry.ZeroOwner.selector);
        new ProofRegistry(address(0));
    }

    function setUp() public {
        reg = new ProofRegistry(owner);
        vm.prank(owner);
        reg.setVerifier(ASSET, verifier, true);
    }

    function _predictProofId(address submitter, bytes32 assetId, bytes32 proofHash, uint256 nonce)
        internal
        view
        returns (bytes32)
    {
        return keccak256(abi.encode(block.chainid, address(reg), assetId, proofHash, submitter, nonce));
    }

    // ------------------------------------------------------------------
    // 1. Happy path (B-hybrid)
    // ------------------------------------------------------------------
    function test_AttachProof_HappyPath() public {
        bytes memory meta = "ipfs://cid";
        bytes32[] memory deps = new bytes32[](0);
        bytes32 hash_ = keccak256("hash");
        bytes32 predicted = _predictProofId(alice, ASSET, hash_, 0);

        vm.prank(alice);
        vm.expectEmit(true, true, true, true);
        emit ProofAttached(ASSET, predicted, alice, keccak256(meta), meta, deps);
        bytes32 pid = reg.attachProof(ASSET, hash_, meta, deps);

        assertEq(pid, predicted);
        assertTrue(reg.proofExists(pid));
        assertEq(reg.getProofCount(ASSET), 1);

        (
            bytes32 a,
            address s,
            bytes32 h,
            bytes32 mh,
            bytes memory head,
            uint16 mlen,
            uint64 ts,
            bytes32[] memory d,
            uint256 f
        ) = reg.getProof(pid);
        assertEq(a, ASSET);
        assertEq(s, alice);
        assertEq(h, hash_);
        assertEq(mh, keccak256(meta));
        assertEq(head.length, 0); // 10 bytes → word-aligned head is empty
        assertEq(mlen, uint16(meta.length));
        assertGt(ts, 0);
        assertEq(d.length, 0);
        assertEq(f, 0);
    }

    function test_MetadataHead_WordAligned() public {
        bytes32[] memory none = new bytes32[](0);

        vm.prank(alice);
        bytes32 p31 = reg.attachProof(ASSET, keccak256("31"), new bytes(31), none);
        (,,,, bytes memory h31, uint16 n31,,,) = reg.getProof(p31);
        assertEq(h31.length, 0);
        assertEq(n31, 31);

        vm.prank(alice);
        bytes32 p32 = reg.attachProof(ASSET, keccak256("32"), new bytes(32), none);
        (,,,, bytes memory h32, uint16 n32,,,) = reg.getProof(p32);
        assertEq(h32.length, 32);
        assertEq(n32, 32);

        vm.prank(alice);
        bytes32 p64 = reg.attachProof(ASSET, keccak256("64"), new bytes(64), none);
        (,,,, bytes memory h64,,,,) = reg.getProof(p64);
        assertEq(h64.length, 64);

        bytes memory m97 = new bytes(97);
        m97[0] = 0xAA;
        m97[95] = 0xBB;
        vm.prank(alice);
        bytes32 p97 = reg.attachProof(ASSET, keccak256("97"), m97, none);
        (,,, bytes32 mh, bytes memory h96, uint16 n97,,,) = reg.getProof(p97);
        assertEq(h96.length, 96);
        assertEq(uint8(h96[0]), 0xAA);
        assertEq(uint8(h96[95]), 0xBB);
        assertEq(n97, 97);
        assertEq(mh, keccak256(m97));
    }

    // ------------------------------------------------------------------
    // 2. Dependency cap
    // ------------------------------------------------------------------
    function test_AttachProof_RevertsWhen_DepsExceedMax() public {
        bytes32[] memory deps = new bytes32[](17);
        vm.prank(alice);
        vm.expectRevert(ProofRegistry.DepsExceedMax.selector);
        reg.attachProof(ASSET, keccak256("h"), "", deps);
    }

    // ------------------------------------------------------------------
    // 3. Dependency existence
    // ------------------------------------------------------------------
    function test_AttachProof_RevertsWhen_DependencyMissing() public {
        bytes32[] memory deps = new bytes32[](1);
        deps[0] = bytes32(uint256(0xDEAD));
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(ProofRegistry.DependencyMissing.selector, deps[0]));
        reg.attachProof(ASSET, keccak256("h"), "", deps);
    }

    // ------------------------------------------------------------------
    // 4. Self-reference (deterministic proofId, nonce = getProofCount before commit)
    // ------------------------------------------------------------------
    function test_AttachProof_RevertsWhen_SelfReference() public {
        bytes32 hash_ = keccak256("h");
        uint256 nextNonce = reg.getProofCount(ASSET); // 0 on a fresh asset
        bytes32 predicted = _predictProofId(alice, ASSET, hash_, nextNonce);
        bytes32[] memory deps = new bytes32[](1);
        deps[0] = predicted;

        vm.prank(alice);
        vm.expectRevert(ProofRegistry.SelfReference.selector);
        reg.attachProof(ASSET, hash_, "", deps);
    }

    // ------------------------------------------------------------------
    // 5. Metadata cap
    // ------------------------------------------------------------------
    function test_AttachProof_RevertsWhen_MetadataTooLong() public {
        uint256 cap = reg.MAX_METADATA_LEN();
        bytes memory tooBig = new bytes(cap + 1);
        bytes32[] memory deps = new bytes32[](0);
        vm.prank(alice);
        vm.expectRevert(ProofRegistry.MetadataTooLong.selector);
        reg.attachProof(ASSET, keccak256("h"), tooBig, deps);
    }

    function test_AttachProof_AcceptsMetadataAtCap() public {
        uint256 cap = reg.MAX_METADATA_LEN();
        bytes memory atCap = new bytes(cap);
        bytes32[] memory deps = new bytes32[](0);
        vm.prank(alice);
        bytes32 pid = reg.attachProof(ASSET, keccak256("h"), atCap, deps);
        (,,,, bytes memory head, uint16 mlen,,,) = reg.getProof(pid);
        assertEq(mlen, uint16(cap));
        assertEq(head.length, 96);
        assertTrue(reg.proofExists(pid));
    }

    function test_MaxMetadataLen_MeetsSpecBounds() public view {
        assertGe(reg.MAX_METADATA_LEN(), 256);
        assertLe(reg.MAX_METADATA_LEN(), 65_535);
    }

    // ------------------------------------------------------------------
    // 6. Pagination boundaries
    // ------------------------------------------------------------------
    function test_GetAssetProofs_Pagination() public {
        bytes32[] memory none = new bytes32[](0);
        for (uint256 i; i < 5; ++i) {
            vm.prank(alice);
            reg.attachProof(ASSET, keccak256(abi.encode(i)), "", none);
        }
        (bytes32[] memory page, uint256 total) = reg.getAssetProofs(ASSET, 0, 5);
        assertEq(page.length, 5);
        assertEq(total, 5);

        (page, total) = reg.getAssetProofs(ASSET, 5, 10);
        assertEq(page.length, 0);
        assertEq(total, 5);

        (page, total) = reg.getAssetProofs(ASSET, 0, 100);
        assertEq(page.length, 5);

        (page, total) = reg.getAssetProofs(ASSET, 2, 2);
        assertEq(page.length, 2);

        // OPTIONAL MAX_PAGE_SIZE: oversize limit is clamped, not reverted.
        (page, total) = reg.getAssetProofs(ASSET, 0, 10_000);
        assertEq(page.length, 5);
        assertEq(total, 5);
    }

    // ------------------------------------------------------------------
    // 7. Flag authorization
    // ------------------------------------------------------------------
    function test_SetProofFlags_OnlyVerifierCanSetVerified() public {
        bytes32[] memory none = new bytes32[](0);
        vm.prank(alice);
        bytes32 pid = reg.attachProof(ASSET, keccak256("h"), "", none);

        uint256 verifiedFlag = reg.FLAG_VERIFIED();

        vm.prank(alice);
        vm.expectRevert(ProofRegistry.NotVerifier.selector);
        reg.setProofFlags(pid, verifiedFlag);

        vm.prank(verifier);
        vm.expectEmit(true, true, false, true);
        emit ProofFlagsUpdated(pid, verifier, 0, verifiedFlag);
        reg.setProofFlags(pid, verifiedFlag);
    }

    function test_SetProofFlags_FlaggingOpenButClearingOwnerOnly() public {
        bytes32[] memory none = new bytes32[](0);
        vm.prank(alice);
        bytes32 pid = reg.attachProof(ASSET, keccak256("h"), "", none);

        uint256 flaggedFlag = reg.FLAG_FLAGGED();

        vm.prank(bob);
        vm.expectEmit(true, true, false, true);
        emit ProofFlagsUpdated(pid, bob, 0, flaggedFlag);
        reg.setProofFlags(pid, flaggedFlag);

        vm.prank(bob);
        vm.expectRevert(ProofRegistry.NotOwner.selector);
        reg.setProofFlags(pid, 0);

        vm.prank(owner);
        reg.setProofFlags(pid, 0);
    }

    function test_SetProofFlags_CustomBitsOwnerOnly() public {
        bytes32[] memory none = new bytes32[](0);
        vm.prank(alice);
        bytes32 pid = reg.attachProof(ASSET, keccak256("h"), "", none);

        uint256 customBit = 1 << 2;
        uint256 flaggedFlag = reg.FLAG_FLAGGED();

        vm.prank(bob);
        vm.expectRevert(ProofRegistry.NotOwner.selector);
        reg.setProofFlags(pid, customBit);

        vm.prank(owner);
        reg.setProofFlags(pid, customBit);

        // Non-owner cannot wipe custom bits when raising FLAG_FLAGGED.
        vm.prank(bob);
        vm.expectRevert(ProofRegistry.NotOwner.selector);
        reg.setProofFlags(pid, flaggedFlag);

        // Non-owner can raise FLAG_FLAGGED while preserving custom bits.
        vm.prank(bob);
        reg.setProofFlags(pid, customBit | flaggedFlag);

        (,,,,,,,, uint256 flags) = reg.getProof(pid);
        assertEq(flags, customBit | flaggedFlag);
    }

    function test_SetProofFlags_NoOpDoesNotEmit() public {
        bytes32[] memory none = new bytes32[](0);
        vm.prank(alice);
        bytes32 pid = reg.attachProof(ASSET, keccak256("h"), "", none);

        vm.recordLogs();
        vm.prank(bob);
        reg.setProofFlags(pid, 0);
        assertEq(vm.getRecordedLogs().length, 0);
    }

    // ------------------------------------------------------------------
    // 8. Non-existent reads
    // ------------------------------------------------------------------
    function test_GetProof_RevertsForUnknown() public {
        vm.expectRevert(ProofRegistry.ProofNotFound.selector);
        reg.getProof(bytes32(uint256(0xDEAD)));
    }

    function test_ProofExists_FalseForUnknown() public view {
        assertFalse(reg.proofExists(bytes32(uint256(0xDEAD))));
    }

    // ------------------------------------------------------------------
    // 9. ERC-165
    // ------------------------------------------------------------------
    function test_SupportsInterface_IERCXXXX_and_IERC165() public view {
        bytes4 computed = IERCXXXX.attachProof.selector ^ IERCXXXX.setProofFlags.selector
            ^ IERCXXXX.getProof.selector ^ IERCXXXX.getAssetProofs.selector ^ IERCXXXX.proofExists.selector
            ^ IERCXXXX.getProofCount.selector ^ IERCXXXX.MAX_METADATA_LEN.selector;
        assertEq(computed, IERCXXXX_ID);
        assertEq(type(IERCXXXX).interfaceId, IERCXXXX_ID);
        assertTrue(reg.supportsInterface(IERCXXXX_ID));
        assertTrue(reg.supportsInterface(type(IERC165).interfaceId));
        assertFalse(reg.supportsInterface(0xffffffff));
    }
}
