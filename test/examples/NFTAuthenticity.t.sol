// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {ProofRegistry} from "../../contracts/core/ProofRegistry.sol";
import {NFTAuthenticity} from "../../contracts/examples/NFTAuthenticity.sol";

contract NFTAuthenticityTest is Test {
    ProofRegistry internal reg;
    NFTAuthenticity internal nft;
    address internal owner = address(0xA11CE);
    address internal artist = address(0xA47);

    function setUp() public {
        reg = new ProofRegistry(owner);
        nft = new NFTAuthenticity(reg);
    }

    function test_AssetIdIsDomainSeparated() public view {
        bytes32 id1 = nft.assetIdFor(address(0x123), 1);
        bytes32 id2 = nft.assetIdFor(address(0x456), 1);
        assertTrue(id1 != id2);
        assertEq(
            id1,
            keccak256(abi.encode(keccak256("ERC8524.asset.token"), block.chainid, address(0x123), uint256(1)))
        );
    }

    function test_AssetTypeTagsPreventCrossTypeCollision() public view {
        // Without an asset-type tag, abi.encode(chainId, uint256(1)) and
        // abi.encode(chainId, address(1)) produce identical bytes on the same chain.
        bytes32 blockId = keccak256(abi.encode(keccak256("ERC8524.asset.block"), block.chainid, uint256(1)));
        bytes32 contractId =
            keccak256(abi.encode(keccak256("ERC8524.asset.contract"), block.chainid, address(1)));
        assertTrue(blockId != contractId);
    }

    function test_AttestAndRetrieve() public {
        bytes32[] memory none = new bytes32[](0);
        vm.prank(artist);
        bytes32 pid = nft.attest(address(0x123), 42, keccak256("coa"), "ipfs://Q...", none);

        (, address s, bytes32 h,,,,,,) = reg.getProof(pid);
        // NFTAuthenticity is the msg.sender in the registry (proxy pattern):
        // the submitter is address(nft), not the EOA artist.
        assertEq(s, address(nft));
        assertEq(h, keccak256("coa"));
    }
}
