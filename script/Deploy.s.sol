// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script, console2} from "forge-std/Script.sol";
import {ProofRegistry} from "../contracts/core/ProofRegistry.sol";
import {IERC8524} from "../contracts/interfaces/IERC8524.sol";

/// @notice Deploys the MIT IERC8524 reference registry.
/// @dev    PRIVATE_KEY is required. OWNER defaults to the signer.
contract Deploy is Script {
    function run() external returns (ProofRegistry reg) {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        address initialOwner = vm.envOr("OWNER", vm.addr(pk));

        vm.startBroadcast(pk);
        reg = new ProofRegistry(initialOwner);
        vm.stopBroadcast();

        console2.log("ProofRegistry deployed at:", address(reg));
        console2.log("Initial owner:", initialOwner);
        console2.logBytes4(type(IERC8524).interfaceId);
    }
}
