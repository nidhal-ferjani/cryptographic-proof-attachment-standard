// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {ProofRegistry} from "../contracts/core/ProofRegistry.sol";
import {IERC8524} from "../contracts/interfaces/IERC8524.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";

/// @dev Minimal extension demonstrating opt-in custom flag bit declaration and authorization.
contract CustomFlagRegistry is ProofRegistry {
    uint256 public constant FLAG_CUSTOM_AUDIT = 1 << 2;

    constructor(address initialOwner) ProofRegistry(initialOwner) {}

    function SUPPORTED_FLAGS() public pure override returns (uint256) {
        return _RESERVED_FLAGS_MASK | FLAG_CUSTOM_AUDIT;
    }

    function _authorizeCustomFlags(bytes32, uint256, uint256) internal view override {
        if (msg.sender != owner) revert NotOwner();
    }
}

/// @notice Covers the 9 mandatory test cases in ERC-8524, B-hybrid head alignment,
///         and adversarial nonce / flag-mask / role-separation / extension scenarios.
contract ProofRegistryTest is Test {
    ProofRegistry internal reg;
    address internal owner = address(0xA11CE);
    address internal alice = address(0xA1);
    address internal bob = address(0xB0);
    address internal verifier = address(0xCAFE);
    address internal challenger = address(0xC4A1);

    bytes32 internal constant ASSET = keccak256("asset/1");
    bytes4 internal constant IERC8524_ID = 0x1d613507;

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
        vm.startPrank(owner);
        reg.setVerifier(ASSET, verifier, true);
        reg.setChallenger(ASSET, challenger, true);
        vm.stopPrank();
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
        assertEq(reg.submitterNonce(ASSET, alice), 1);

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
    // 1b. Adversarial: per-(assetId, submitter) nonce front-run immunity
    // ------------------------------------------------------------------
    function test_AttachProof_FrontRunByOtherSubmitterDoesNotBreakPrecomputedId() public {
        bytes32[] memory none = new bytes32[](0);
        bytes32 h1 = keccak256("alice-p1");
        bytes32 h2 = keccak256("alice-p2");

        // Alice precomputes her first proofId off-chain (nonce = 0) and prepares a dependent tx.
        uint256 aliceNonce = reg.submitterNonce(ASSET, alice);
        assertEq(aliceNonce, 0);
        bytes32 predictedP1 = _predictProofId(alice, ASSET, h1, aliceNonce);
        bytes32[] memory depsForP2 = new bytes32[](1);
        depsForP2[0] = predictedP1;

        // Attacker Bob front-runs by attaching 3 proofs to the exact same ASSET first.
        for (uint256 i; i < 3; ++i) {
            vm.prank(bob);
            reg.attachProof(ASSET, keccak256(abi.encode("bob-spam", i)), "", none);
        }
        assertEq(reg.getProofCount(ASSET), 3);
        assertEq(reg.submitterNonce(ASSET, bob), 3);
        assertEq(reg.submitterNonce(ASSET, alice), 0);

        // Alice's two same-block calls still succeed with her exact precomputed ID.
        vm.prank(alice);
        bytes32 actualP1 = reg.attachProof(ASSET, h1, "", none);
        assertEq(actualP1, predictedP1);

        vm.prank(alice);
        bytes32 actualP2 = reg.attachProof(ASSET, h2, "", depsForP2);
        assertTrue(reg.proofExists(actualP2));
        assertEq(reg.submitterNonce(ASSET, alice), 2);
    }

    function test_AttachProof_RevertDoesNotIncrementNonce() public {
        bytes32[] memory badDeps = new bytes32[](1);
        badDeps[0] = bytes32(uint256(0xDEAD));

        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(ProofRegistry.DependencyMissing.selector, badDeps[0]));
        reg.attachProof(ASSET, keccak256("fail"), "", badDeps);

        assertEq(reg.submitterNonce(ASSET, alice), 0);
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
    // 4. Self-reference (deterministic proofId, per-(assetId, submitter) nonce)
    // ------------------------------------------------------------------
    function test_AttachProof_RevertsWhen_SelfReference() public {
        bytes32 hash_ = keccak256("h");
        uint256 nextNonce = reg.submitterNonce(ASSET, alice);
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
    // 7. Flag authorization, role separation, masks & commutativity
    // ------------------------------------------------------------------
    function test_SetProofFlags_OnlyVerifierCanSetOrClearVerified() public {
        bytes32[] memory none = new bytes32[](0);
        vm.prank(alice);
        bytes32 pid = reg.attachProof(ASSET, keccak256("h"), "", none);

        uint256 verifiedFlag = reg.FLAG_VERIFIED();

        vm.prank(alice);
        vm.expectRevert(ProofRegistry.NotVerifier.selector);
        reg.setProofFlags(pid, verifiedFlag, 0);

        vm.prank(challenger);
        vm.expectRevert(ProofRegistry.NotVerifier.selector);
        reg.setProofFlags(pid, verifiedFlag, 0);

        vm.prank(verifier);
        vm.expectEmit(true, true, false, true);
        emit ProofFlagsUpdated(pid, verifier, 0, verifiedFlag);
        reg.setProofFlags(pid, verifiedFlag, 0);

        vm.prank(owner);
        vm.expectRevert(ProofRegistry.NotVerifier.selector);
        reg.setProofFlags(pid, 0, verifiedFlag);

        vm.prank(verifier);
        vm.expectEmit(true, true, false, true);
        emit ProofFlagsUpdated(pid, verifier, verifiedFlag, 0);
        reg.setProofFlags(pid, 0, verifiedFlag);
    }

    function test_SetProofFlags_FlaggingRequiresChallengerOrOwner() public {
        bytes32[] memory none = new bytes32[](0);
        vm.prank(alice);
        bytes32 pid = reg.attachProof(ASSET, keccak256("h"), "", none);

        uint256 flaggedFlag = reg.FLAG_FLAGGED();

        // Random address cannot grief by raising FLAG_FLAGGED.
        vm.prank(bob);
        vm.expectRevert(ProofRegistry.NotAuthorizedToFlag.selector);
        reg.setProofFlags(pid, flaggedFlag, 0);

        // Verifier is NOT a challenger by default (separation of duties).
        vm.prank(verifier);
        vm.expectRevert(ProofRegistry.NotAuthorizedToFlag.selector);
        reg.setProofFlags(pid, flaggedFlag, 0);

        // Registered challenger can raise FLAG_FLAGGED.
        vm.prank(challenger);
        vm.expectEmit(true, true, false, true);
        emit ProofFlagsUpdated(pid, challenger, 0, flaggedFlag);
        reg.setProofFlags(pid, flaggedFlag, 0);

        // Challenger cannot clear FLAG_FLAGGED; only owner (resolver) can.
        vm.prank(challenger);
        vm.expectRevert(ProofRegistry.NotOwner.selector);
        reg.setProofFlags(pid, 0, flaggedFlag);

        vm.prank(owner);
        vm.expectEmit(true, true, false, true);
        emit ProofFlagsUpdated(pid, owner, flaggedFlag, 0);
        reg.setProofFlags(pid, 0, flaggedFlag);
    }

    function test_SetProofFlags_ConcurrentDisjointMasksCommute() public {
        bytes32[] memory none = new bytes32[](0);
        uint256 verifiedFlag = reg.FLAG_VERIFIED();
        uint256 flaggedFlag = reg.FLAG_FLAGGED();
        uint256 bothFlags = verifiedFlag | flaggedFlag;

        vm.prank(alice);
        bytes32 pidA = reg.attachProof(ASSET, keccak256("order-A"), "", none);
        vm.prank(alice);
        bytes32 pidB = reg.attachProof(ASSET, keccak256("order-B"), "", none);

        // Order 1: verifier sets FLAG_VERIFIED, then challenger raises FLAG_FLAGGED.
        vm.prank(verifier);
        vm.expectEmit(true, true, false, true);
        emit ProofFlagsUpdated(pidA, verifier, 0, verifiedFlag);
        reg.setProofFlags(pidA, verifiedFlag, 0);

        vm.prank(challenger);
        vm.expectEmit(true, true, false, true);
        emit ProofFlagsUpdated(pidA, challenger, verifiedFlag, bothFlags);
        reg.setProofFlags(pidA, flaggedFlag, 0);

        // Order 2 (front-run): challenger raises FLAG_FLAGGED BEFORE verifier sets FLAG_VERIFIED.
        vm.prank(challenger);
        vm.expectEmit(true, true, false, true);
        emit ProofFlagsUpdated(pidB, challenger, 0, flaggedFlag);
        reg.setProofFlags(pidB, flaggedFlag, 0);

        vm.prank(verifier);
        vm.expectEmit(true, true, false, true);
        emit ProofFlagsUpdated(pidB, verifier, flaggedFlag, bothFlags);
        reg.setProofFlags(pidB, verifiedFlag, 0);

        // Final states are identical in both orders.
        (,,,,,,,, uint256 flagsA) = reg.getProof(pidA);
        (,,,,,,,, uint256 flagsB) = reg.getProof(pidB);
        assertEq(flagsA, bothFlags);
        assertEq(flagsB, bothFlags);

        // Owner clearing FLAG_FLAGGED preserves FLAG_VERIFIED without requiring verifier role.
        vm.prank(owner);
        reg.setProofFlags(pidB, 0, flaggedFlag);
        (,,,,,,,, uint256 afterClear) = reg.getProof(pidB);
        assertEq(afterClear, verifiedFlag);
    }

    function test_SetProofFlags_ConflictingMasksRevert() public {
        bytes32[] memory none = new bytes32[](0);
        vm.prank(alice);
        bytes32 pid = reg.attachProof(ASSET, keccak256("h"), "", none);

        uint256 flaggedFlag = reg.FLAG_FLAGGED();
        uint256 verifiedFlag = reg.FLAG_VERIFIED();

        vm.prank(owner);
        vm.expectRevert(ProofRegistry.ConflictingFlagMasks.selector);
        reg.setProofFlags(pid, flaggedFlag, flaggedFlag);

        vm.prank(verifier);
        vm.expectRevert(ProofRegistry.ConflictingFlagMasks.selector);
        reg.setProofFlags(pid, verifiedFlag | flaggedFlag, verifiedFlag);
    }

    function test_SetProofFlags_UnauthorizedNoOpStillReverts() public {
        bytes32[] memory none = new bytes32[](0);
        vm.prank(alice);
        bytes32 pid = reg.attachProof(ASSET, keccak256("h"), "", none);

        uint256 verifiedFlag = reg.FLAG_VERIFIED();
        vm.prank(verifier);
        reg.setProofFlags(pid, verifiedFlag, 0);

        // Even though FLAG_VERIFIED is already set, unauthorized caller MUST still revert.
        vm.prank(bob);
        vm.expectRevert(ProofRegistry.NotVerifier.selector);
        reg.setProofFlags(pid, verifiedFlag, 0);
    }

    function test_SetProofFlags_AuthorizedNoOpDoesNotEmit() public {
        bytes32[] memory none = new bytes32[](0);
        vm.prank(alice);
        bytes32 pid = reg.attachProof(ASSET, keccak256("h"), "", none);

        uint256 verifiedFlag = reg.FLAG_VERIFIED();
        vm.prank(verifier);
        reg.setProofFlags(pid, verifiedFlag, 0);

        vm.recordLogs();
        vm.prank(verifier);
        reg.setProofFlags(pid, verifiedFlag, 0);
        assertEq(vm.getRecordedLogs().length, 0);

        vm.recordLogs();
        vm.prank(bob);
        reg.setProofFlags(pid, 0, 0);
        assertEq(vm.getRecordedLogs().length, 0);
    }

    function test_SetProofFlags_UnsupportedBitsRevert() public {
        assertEq(reg.SUPPORTED_FLAGS(), reg.FLAG_FLAGGED() | reg.FLAG_VERIFIED());

        bytes32[] memory none = new bytes32[](0);
        vm.prank(alice);
        bytes32 pid = reg.attachProof(ASSET, keccak256("h"), "", none);

        // Even owner cannot set or clear undocumented bits 2..255 on base ProofRegistry.
        vm.prank(owner);
        vm.expectRevert(ProofRegistry.UnsupportedFlagBit.selector);
        reg.setProofFlags(pid, 1 << 2, 0);

        vm.prank(owner);
        vm.expectRevert(ProofRegistry.UnsupportedFlagBit.selector);
        reg.setProofFlags(pid, 0, 1 << 255);
    }

    function test_SetProofFlags_CustomExtensionHookWorks() public {
        CustomFlagRegistry ext = new CustomFlagRegistry(owner);
        bytes32[] memory none = new bytes32[](0);
        vm.prank(alice);
        bytes32 pid = ext.attachProof(ASSET, keccak256("ext"), "", none);

        uint256 bit2 = ext.FLAG_CUSTOM_AUDIT();
        assertEq(ext.SUPPORTED_FLAGS(), ext.FLAG_FLAGGED() | ext.FLAG_VERIFIED() | bit2);

        // Non-owner cannot set bit 2.
        vm.prank(bob);
        vm.expectRevert(ProofRegistry.NotOwner.selector);
        ext.setProofFlags(pid, bit2, 0);

        // Owner can set and clear bit 2.
        vm.prank(owner);
        ext.setProofFlags(pid, bit2, 0);
        (,,,,,,,, uint256 f1) = ext.getProof(pid);
        assertEq(f1, bit2);

        // Unsupported bit 3 still reverts even for owner.
        vm.prank(owner);
        vm.expectRevert(ProofRegistry.UnsupportedFlagBit.selector);
        ext.setProofFlags(pid, 1 << 3, 0);

        vm.prank(owner);
        ext.setProofFlags(pid, 0, bit2);
        (,,,,,,,, uint256 f2) = ext.getProof(pid);
        assertEq(f2, 0);
    }

    // ------------------------------------------------------------------
    // 8. Non-existent reads & flag updates
    // ------------------------------------------------------------------
    function test_GetProof_RevertsForUnknown() public {
        vm.expectRevert(ProofRegistry.ProofNotFound.selector);
        reg.getProof(bytes32(uint256(0xDEAD)));
    }

    function test_SetProofFlags_RevertsForUnknown() public {
        vm.expectRevert(ProofRegistry.ProofNotFound.selector);
        reg.setProofFlags(bytes32(uint256(0xDEAD)), 0, 0);
    }

    function test_ProofExists_FalseForUnknown() public view {
        assertFalse(reg.proofExists(bytes32(uint256(0xDEAD))));
    }

    // ------------------------------------------------------------------
    // 9. ERC-165
    // ------------------------------------------------------------------
    function test_SupportsInterface_IERC8524_and_IERC165() public view {
        bytes4 computed = IERC8524.attachProof.selector ^ IERC8524.setProofFlags.selector
            ^ IERC8524.getProof.selector ^ IERC8524.getAssetProofs.selector ^ IERC8524.proofExists.selector
            ^ IERC8524.getProofCount.selector ^ IERC8524.MAX_METADATA_LEN.selector;
        assertEq(computed, IERC8524_ID);
        assertEq(type(IERC8524).interfaceId, IERC8524_ID);
        assertTrue(reg.supportsInterface(IERC8524_ID));
        assertTrue(reg.supportsInterface(type(IERC165).interfaceId));
        assertFalse(reg.supportsInterface(0xffffffff));
    }
}
