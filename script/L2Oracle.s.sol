// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.13;

import {Script, console} from "forge-std/Script.sol";
import {L2Oracle} from "../src/L2Oracle.sol";

/**
 * @title L2OracleScript
 * @notice Deployment & initialization scripts for L2Oracle on Base
 * @dev Deploy L2 first, then deploy L1 relay, then call InitializeL2OracleScript
 *
 * Usage:
 *   forge script script/L2Oracle.s.sol:L2OracleScript --rpc-url base --broadcast --verify
 *   forge script script/L2Oracle.s.sol:InitializeL2OracleScript --rpc-url base --broadcast
 *
 * Environment Variables Required:
 *   (Deploy): ORACLE_NAME - Optional oracle name (default: CANA/USD at Maseer)
 *   (Init):   L2_ORACLE_ADDRESS - Deployed L2 oracle address
 *            L1_RELAY_ADDRESS  - Deployed L1 relay address
 */
contract L2OracleScript is Script {

    // Base L2CrossDomainMessenger (predeploy)
    address public constant L2_MESSENGER = 0x4200000000000000000000000000000000000007;

    address public l2OracleAddress;

    function run() public {
        // Get oracle name from environment or use default
        string memory oracleName;
        try vm.envString("ORACLE_NAME") returns (string memory name) {
            // Use provided name only if non-empty
            oracleName = bytes(name).length > 0 ? name : "CANA/USD@Maseer";
        } catch {
            oracleName = "CANA/USD@Maseer";
        }

        vm.startBroadcast();

        address deployer = msg.sender;
        console.log("Deployer address: ", deployer);

        _deployL2Oracle(oracleName);

        vm.stopBroadcast();
    }

    function _deployL2Oracle(string memory oracleName) internal {
        console.log("========= Deploying L2Oracle on Base =========");
        console.log();
        console.log("L2 Messenger:    ", L2_MESSENGER);
        console.log("Oracle Name:     ", oracleName);
        console.log();

        // Deploy L2Oracle
        L2Oracle oracle = new L2Oracle(
            L2_MESSENGER,
            oracleName
        );

        l2OracleAddress = address(oracle);

        console.log();
        console.log("********* Deployed L2Oracle *********");
        console.log("L2Oracle Address:", address(oracle));
        console.log("Messenger:       ", address(oracle.messenger()));
        console.log("Oracle Name:     ", oracle.description());
        console.log("Decimals:        ", oracle.decimals());
        console.log("Version:         ", oracle.version());
        console.log("Latest Round:    ", oracle.latestRound());
        console.log();
        console.log("IMPORTANT: Deploy L1OracleRelay on mainnet, then run InitializeL2OracleScript");
        console.log();
    }

    function getL2OracleAddress() external view returns (address) {
        return l2OracleAddress;
    }
}

contract InitializeL2OracleScript is Script {
    function run() public {
        address l2Oracle = vm.envAddress("L2_ORACLE_ADDRESS");
        address l1Relay = vm.envAddress("L1_RELAY_ADDRESS");

        require(l2Oracle != address(0), "L2_ORACLE_ADDRESS must be set");
        require(l1Relay != address(0), "L1_RELAY_ADDRESS must be set");

        vm.startBroadcast();

        L2Oracle(l2Oracle).initializeL1Relay(l1Relay);

        vm.stopBroadcast();

        console.log("Initialized L2Oracle at", l2Oracle);
        console.log("Authorized L1 relay:", l1Relay);
    }
}
