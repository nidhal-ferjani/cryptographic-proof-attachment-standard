// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC8524} from "../interfaces/IERC8524.sol";

/// @title NFTAuthenticity — Worked example of ERC-8524 for NFT provenance.
/// @notice Demonstrates how a contract attaches authenticity proofs to NFTs
///         using a domain-separated `assetId` and an external ERC-8524 registry.
contract NFTAuthenticity {
    bytes32 public constant ASSET_TYPE_TOKEN = keccak256("ERC8524.asset.token");

    IERC8524 public immutable registry;

    event Attested(address indexed nftContract, uint256 indexed tokenId, bytes32 proofId);

    constructor(IERC8524 registry_) {
        registry = registry_;
    }

    /// @dev Recommended `assetId` derivation for tokens: type tag + chain + contract + tokenId.
    function assetIdFor(address nftContract, uint256 tokenId) public view returns (bytes32) {
        return keccak256(abi.encode(ASSET_TYPE_TOKEN, block.chainid, nftContract, tokenId));
    }

    /// @notice Attach an authenticity proof (e.g. signed COA hash) to an NFT.
    /// @param nftContract NFT contract address.
    /// @param tokenId     NFT token ID.
    /// @param coaHash     keccak256 of off-chain certificate-of-authenticity bytes.
    /// @param ipfsCid     IPFS CID pointer to the certificate (≤ 256 B).
    /// @param parents     Optional prerequisite proofs (e.g. prior owner attestation).
    function attest(
        address nftContract,
        uint256 tokenId,
        bytes32 coaHash,
        bytes calldata ipfsCid,
        bytes32[] calldata parents
    ) external returns (bytes32 proofId) {
        bytes32 assetId = assetIdFor(nftContract, tokenId);
        proofId = registry.attachProof(assetId, coaHash, ipfsCid, parents);
        emit Attested(nftContract, tokenId, proofId);
    }
}
