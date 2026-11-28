// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {ProofRegistry} from "../contracts/core/ProofRegistry.sol";

/// @notice Gas-measurement suite. Each test performs exactly ONE targeted call
///         so that `forge snapshot` produces a per-scenario, diff-able number.
///
/// Workflow:
///   forge snapshot --match-path test/ProofRegistry.gas.t.sol
///                            → writes those rows into .gas-snapshot (commit it)
///   forge snapshot --check --match-path test/ProofRegistry.gas.t.sol
///                            → CI: fails the PR if a gas scenario regresses
///   forge test --match-path test/ProofRegistry.gas.t.sol -vv
///                            → prints absolute gas via emit log_named_uint
///
/// Numbers reported in README.md are derived from this file.
contract ProofRegistryGasTest is Test {
    ProofRegistry internal reg;
    address internal owner = address(0xA11CE);
    address internal alice = address(0xA1);
    address internal verifier = address(0xCAFE);
    address internal challenger = address(0xC4A1);

    bytes32 internal constant ASSET = keccak256("gas/asset");
    bytes32 internal constant ASSET_50 = keccak256("gas/asset-50");

    /// @dev 16 pre-attached proofs reusable as dependencies in each test.
    bytes32[16] internal seeds;

    function setUp() public {
        reg = new ProofRegistry(owner);
        vm.startPrank(owner);
        reg.setVerifier(ASSET, verifier, true);
        reg.setChallenger(ASSET, challenger, true);
        vm.stopPrank();

        bytes32[] memory none = new bytes32[](0);
        for (uint256 i; i < 16; ++i) {
            vm.prank(alice);
            seeds[i] = reg.attachProof(ASSET, keccak256(abi.encode("seed", i)), "", none);
        }

        for (uint256 i; i < 50; ++i) {
            vm.prank(alice);
            reg.attachProof(ASSET_50, keccak256(abi.encode("page50", i)), "", none);
        }
    }

    // ------------------------------------------------------------------
    // Helpers
    // ------------------------------------------------------------------
    function _meta(uint256 len) internal pure returns (bytes memory m) {
        m = new bytes(len);
        for (uint256 i; i < len; ++i) {
            m[i] = 0x42;
        }
    }

    function _depsFromSeeds(uint256 n) internal view returns (bytes32[] memory d) {
        d = new bytes32[](n);
        for (uint256 i; i < n; ++i) {
            d[i] = seeds[i];
        }
    }

    // ------------------------------------------------------------------
    // attachProof scenarios
    // ------------------------------------------------------------------
    function test_Gas_AttachProof_0Deps_0Meta() public {
        bytes32[] memory deps = new bytes32[](0);
        bytes memory meta = "";
        uint256 g0 = gasleft();
        vm.prank(alice);
        reg.attachProof(ASSET, keccak256("h1"), meta, deps);
        emit log_named_uint("gas:attach:0deps:0B", g0 - gasleft());
    }

    function test_Gas_AttachProof_0Deps_32Meta() public {
        bytes32[] memory deps = new bytes32[](0);
        bytes memory meta = _meta(32);
        uint256 g0 = gasleft();
        vm.prank(alice);
        reg.attachProof(ASSET, keccak256("h2"), meta, deps);
        emit log_named_uint("gas:attach:0deps:32B", g0 - gasleft());
    }

    function test_Gas_AttachProof_4Deps_64Meta() public {
        bytes32[] memory deps = _depsFromSeeds(4);
        bytes memory meta = _meta(64);
        uint256 g0 = gasleft();
        vm.prank(alice);
        reg.attachProof(ASSET, keccak256("h3"), meta, deps);
        emit log_named_uint("gas:attach:4deps:64B", g0 - gasleft());
    }

    function test_Gas_AttachProof_8Deps_128Meta() public {
        bytes32[] memory deps = _depsFromSeeds(8);
        bytes memory meta = _meta(128);
        uint256 g0 = gasleft();
        vm.prank(alice);
        reg.attachProof(ASSET, keccak256("h4"), meta, deps);
        emit log_named_uint("gas:attach:8deps:128B", g0 - gasleft());
    }

    function test_Gas_AttachProof_16Deps_256Meta() public {
        bytes32[] memory deps = _depsFromSeeds(16);
        bytes memory meta = _meta(256);
        uint256 g0 = gasleft();
        vm.prank(alice);
        reg.attachProof(ASSET, keccak256("h5"), meta, deps);
        emit log_named_uint("gas:attach:16deps:256B", g0 - gasleft());
    }

    // ------------------------------------------------------------------
    // setProofFlags scenarios
    // ------------------------------------------------------------------
    function test_Gas_SetProofFlags_Verified() public {
        bytes32 pid = seeds[0];
        // Cache BEFORE prank: FLAG_VERIFIED() is a static call that would
        // otherwise consume the prank, leaving setProofFlags unpranked.
        uint256 verifiedFlag = reg.FLAG_VERIFIED();
        uint256 g0 = gasleft();
        vm.prank(verifier);
        reg.setProofFlags(pid, verifiedFlag, 0);
        emit log_named_uint("gas:setFlags:verified", g0 - gasleft());
    }

    function test_Gas_SetProofFlags_FlaggedRaise() public {
        bytes32 pid = seeds[0];
        uint256 flaggedFlag = reg.FLAG_FLAGGED();
        uint256 g0 = gasleft();
        vm.prank(challenger);
        reg.setProofFlags(pid, flaggedFlag, 0);
        emit log_named_uint("gas:setFlags:flagged", g0 - gasleft());
    }

    function test_Gas_SetProofFlags_FlaggedClear() public {
        bytes32 pid = seeds[0];
        uint256 flaggedFlag = reg.FLAG_FLAGGED();
        vm.prank(challenger);
        reg.setProofFlags(pid, flaggedFlag, 0);

        uint256 g0 = gasleft();
        vm.prank(owner);
        reg.setProofFlags(pid, 0, flaggedFlag);
        emit log_named_uint("gas:setFlags:clear", g0 - gasleft());
    }

    // ------------------------------------------------------------------
    // View functions (priced via STATICCALL semantics)
    // ------------------------------------------------------------------
    function test_Gas_GetProof() public {
        bytes32 pid = seeds[0];
        uint256 g0 = gasleft();
        reg.getProof(pid);
        emit log_named_uint("gas:getProof", g0 - gasleft());
    }

    function test_Gas_ProofExists() public {
        bytes32 pid = seeds[0];
        uint256 g0 = gasleft();
        reg.proofExists(pid);
        emit log_named_uint("gas:proofExists", g0 - gasleft());
    }

    function test_Gas_GetAssetProofs_50() public {
        uint256 g0 = gasleft();
        (bytes32[] memory page, uint256 total) = reg.getAssetProofs(ASSET_50, 0, 50);
        uint256 used = g0 - gasleft();
        emit log_named_uint("gas:getAssetProofs:50", used);
        assertEq(page.length, 50);
        assertEq(total, 50);
    }
}
