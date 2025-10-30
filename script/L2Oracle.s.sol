// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.13;

import {Script, console} from "forge-std/Script.sol";
import {L2Oracle} from "../src/L2Oracle.sol";

/**
 * @title L2OracleScript
 * @notice Deployment script for L2Oracle on Base
 * @dev Deploy this FIRST using CREATE2 with a known salt, OR after calculating
 *      the L1OracleRelay address using CREATE2 prediction
 *
 * Usage:
 *   forge script script/L2Oracle.s.sol:L2OracleScript --rpc-url base --broadcast --verify
 *
 * Environment Variables Required:
 *   L1_RELAY_ADDRESS - Address of L1OracleRelay on mainnet (use predicted address if using CREATE2)
 *   ORACLE_NAME - Name of the oracle (default: "CANA/USD@Maseer")
 */
contract L2OracleScript is Script {

    // Base L2CrossDomainMessenger (predeploy)
    address public constant L2_MESSENGER = 0x4200000000000000000000000000000000000007;

    address public l2OracleAddress;

    function run() public {
        // Get L1 relay address from environment
        address l1Relay = vm.envAddress("L1_RELAY_ADDRESS");

        // Get oracle name from environment or use default
        string memory oracleName;
        try vm.envString("ORACLE_NAME") returns (string memory name) {
            oracleName = name;
        } catch {
            oracleName = "CANA/USD@Maseer";
        }

        require(l1Relay != address(0), "L1_RELAY_ADDRESS must be set");

        vm.startBroadcast();

        address deployer = msg.sender;
        console.log("Deployer address: ", deployer);

        _deployL2Oracle(l1Relay, oracleName);

        vm.stopBroadcast();
    }

    function _deployL2Oracle(address l1Relay, string memory oracleName) internal {
        console.log("========= Deploying L2Oracle on Base =========");
        console.log();
        console.log("L2 Messenger:    ", L2_MESSENGER);
        console.log("L1 Relay:        ", l1Relay);
        console.log("Oracle Name:     ", oracleName);
        console.log();

        // Deploy L2Oracle
        L2Oracle oracle = new L2Oracle(
            L2_MESSENGER,
            l1Relay,
            oracleName
        );

        l2OracleAddress = address(oracle);

        console.log();
        console.log("********* Deployed L2Oracle *********");
        console.log("L2Oracle Address:", address(oracle));
        console.log("Messenger:       ", address(oracle.messenger()));
        console.log("L1 Relay:        ", oracle.l1Relay());
        console.log("Oracle Name:     ", oracle.description());
        console.log("Decimals:        ", oracle.decimals());
        console.log("Version:         ", oracle.version());
        console.log("Latest Round:    ", oracle.latestRound());
        console.log();
        console.log("IMPORTANT: Use this address when deploying L1OracleRelay on mainnet");
        console.log();
    }

    function getL2OracleAddress() external view returns (address) {
        return l2OracleAddress;
    }
}
