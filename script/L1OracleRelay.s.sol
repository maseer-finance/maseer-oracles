// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.13;

import {Script, console} from "forge-std/Script.sol";
import {L1OracleRelay} from "../src/L1OracleRelay.sol";
import {AggregatorV3Interface} from "../src/MaseerAggregatorLens.sol";

/**
 * @title L1OracleRelayScript
 * @notice Deployment script for L1OracleRelay on Ethereum mainnet
 * @dev Deploy this AFTER deploying L2Oracle on Base
 *
 * Usage:
 *   forge script script/L1OracleRelay.s.sol:L1OracleRelayScript --rpc-url mainnet --broadcast --verify
 *
 * Environment Variables Required:
 *   L1_ORACLE_ADDRESS - Address of MaseerAggregatorLens on mainnet
 *   L2_ORACLE_ADDRESS - Address of L2Oracle on Base
 */
contract L1OracleRelayScript is Script {

    // Mainnet Base L1CrossDomainMessenger
    address public constant L1_MESSENGER = 0x866E82a600A1414e583f7F13623F1aC5d58b0Afa;

    address public l1RelayAddress;

    function run() public {
        // Get L1 oracle address from environment
        address l1Oracle = vm.envAddress("L1_ORACLE_ADDRESS");

        // Get L2 oracle address from environment
        address l2Oracle = vm.envAddress("L2_ORACLE_ADDRESS");

        require(l1Oracle != address(0), "L1_ORACLE_ADDRESS must be set");
        require(l2Oracle != address(0), "L2_ORACLE_ADDRESS must be set");

        vm.startBroadcast();

        address deployer = msg.sender;
        console.log("Deployer address: ", deployer);

        _deployL1Relay(l1Oracle, l2Oracle);

        vm.stopBroadcast();
    }

    function _deployL1Relay(
        address l1Oracle,
        address l2Oracle
    ) internal {
        console.log("========= Deploying L1OracleRelay on Mainnet =========");
        console.log();
        console.log("L1 Oracle:       ", l1Oracle);
        console.log("L1 Messenger:    ", L1_MESSENGER);
        console.log("L2 Oracle:       ", l2Oracle);
        console.log("Min Gas Limit:   ", 200_000, "(hardcoded constant)");
        console.log();

        // Verify L1 Oracle is valid
        AggregatorV3Interface oracle = AggregatorV3Interface(l1Oracle);
        string memory description = oracle.description();
        uint8 decimals = oracle.decimals();
        console.log("L1 Oracle Info:");
        console.log("  Description:   ", description);
        console.log("  Decimals:      ", decimals);
        console.log();

        // Deploy L1OracleRelay
        L1OracleRelay relay = new L1OracleRelay(
            l1Oracle,
            L1_MESSENGER,
            l2Oracle
        );

        l1RelayAddress = address(relay);

        console.log();
        console.log("********* Deployed L1OracleRelay *********");
        console.log("L1Relay Address: ", address(relay));
        console.log("L1 Oracle:       ", address(relay.l1Oracle()));
        console.log("Messenger:       ", address(relay.messenger()));
        console.log("L2 Oracle:       ", relay.l2Oracle());
        console.log("Min Gas Limit:   ", relay.MIN_GAS_LIMIT());
        console.log();
        console.log("IMPORTANT: Verify L2Oracle on Base has this relay address authorized");
        console.log("           L2Oracle.l1Relay() should equal: ", address(relay));
        console.log();
        console.log("To relay a price update, call:");
        console.log("  L1OracleRelay.relayPrice()");
        console.log();
    }

    function getL1RelayAddress() external view returns (address) {
        return l1RelayAddress;
    }
}
