// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.13;

import {Script, console} from "forge-std/Script.sol";
import {L1OracleRelay} from "../src/L1OracleRelay.sol";
import {L2Oracle} from "../src/L2Oracle.sol";
import {Create2Deployer} from "./Create2Deployer.sol";

/**
 * @title DeployWithCreate2Script
 * @notice Complete deployment workflow using CREATE2 for deterministic addresses
 * @dev This script handles the full deployment process:
 *      1. Predict L1OracleRelay address using CREATE2
 *      2. Guide user to deploy L2Oracle with predicted address
 *      3. Deploy L1OracleRelay using CREATE2
 *
 * Usage:
 *   Step 1: Predict L1OracleRelay address on mainnet
 *     forge script script/DeployWithCreate2.s.sol:PredictL1RelayAddress --rpc-url mainnet
 *
 *   Step 2: Deploy L2Oracle on Base with predicted address
 *     L1_RELAY_ADDRESS=<predicted_address> forge script script/DeployWithCreate2.s.sol:DeployL2Oracle --rpc-url base --broadcast --verify
 *
 *   Step 3: Deploy L1OracleRelay on mainnet using CREATE2
 *     L2_ORACLE_ADDRESS=<deployed_l2_address> forge script script/DeployWithCreate2.s.sol:DeployL1RelayCreate2 --rpc-url mainnet --broadcast --verify
 */

/**
 * @title PredictL1RelayAddress
 * @notice Step 1: Predict the L1OracleRelay address before deployment
 */
contract PredictL1RelayAddress is Script {

    // Use a well-known CREATE2 factory or deploy your own
    // For this example, we'll use a deterministic salt
    bytes32 public constant SALT = keccak256("MASEER_L1_ORACLE_RELAY_V1");

    function run() public view {
        // Get configuration from environment
        address l1Oracle = vm.envAddress("L1_ORACLE_ADDRESS");
        address l2Oracle = vm.envOr("L2_ORACLE_ADDRESS", address(0x0));
        uint32 minGasLimit = uint32(vm.envOr("MIN_GAS_LIMIT", uint256(200000)));
        address deployer = vm.envAddress("DEPLOYER_ADDRESS");

        // Note: We use a placeholder for l2Oracle since we don't know it yet
        // The bytecode will be finalized in Step 3
        if (l2Oracle == address(0)) {
            l2Oracle = address(0x1111111111111111111111111111111111111111);
            console.log("WARNING: Using placeholder L2 Oracle address for prediction");
            console.log("You MUST deploy L2Oracle first, then come back to Step 3");
            console.log();
        }

        console.log("========= Predicting L1OracleRelay Address =========");
        console.log();
        console.log("Configuration:");
        console.log("  Salt:           ", vm.toString(SALT));
        console.log("  Deployer:       ", deployer);
        console.log("  L1 Oracle:      ", l1Oracle);
        console.log("  L2 Oracle:      ", l2Oracle);
        console.log("  Min Gas Limit:  ", minGasLimit);
        console.log();

        // Generate the bytecode
        bytes memory bytecode = abi.encodePacked(
            type(L1OracleRelay).creationCode,
            abi.encode(
                l1Oracle,
                0x866E82a600A1414e583f7F13623F1aC5d58b0Afa, // L1 Messenger
                l2Oracle,
                minGasLimit
            )
        );

        // Compute CREATE2 address
        address predicted = _computeCreate2(SALT, keccak256(bytecode), deployer);

        console.log("********* Predicted L1OracleRelay Address *********");
        console.log("Address: ", predicted);
        console.log();
        console.log("NEXT STEPS:");
        console.log("1. Save this address");
        console.log("2. Deploy L2Oracle on Base with this address:");
        console.log("   export L1_RELAY_ADDRESS=", predicted);
        console.log("   forge script script/DeployWithCreate2.s.sol:DeployL2Oracle --rpc-url base --broadcast --verify");
        console.log();
        console.log("3. After L2Oracle is deployed, deploy L1OracleRelay:");
        console.log("   export L2_ORACLE_ADDRESS=<deployed_l2_address>");
        console.log("   forge script script/DeployWithCreate2.s.sol:DeployL1RelayCreate2 --rpc-url mainnet --broadcast --verify");
        console.log();
    }

    function _computeCreate2(
        bytes32 salt,
        bytes32 bytecodeHash,
        address deployer_
    ) internal pure returns (address) {
        bytes32 hash = keccak256(
            abi.encodePacked(bytes1(0xff), deployer_, salt, bytecodeHash)
        );
        return address(uint160(uint256(hash)));
    }
}

/**
 * @title DeployL2Oracle
 * @notice Step 2: Deploy L2Oracle on Base with predicted L1 relay address
 */
contract DeployL2Oracle is Script {

    // Base L2CrossDomainMessenger (predeploy)
    address public constant L2_MESSENGER = 0x4200000000000000000000000000000000000007;

    function run() public {
        // Get predicted L1 relay address
        address l1Relay = vm.envAddress("L1_RELAY_ADDRESS");

        // Get oracle name
        string memory oracleName;
        try vm.envString("ORACLE_NAME") returns (string memory name) {
            oracleName = name;
        } catch {
            oracleName = "CANA/USD@Maseer";
        }

        console.log("========= Deploying L2Oracle on Base =========");
        console.log();
        console.log("Configuration:");
        console.log("  L2 Messenger:   ", L2_MESSENGER);
        console.log("  L1 Relay:       ", l1Relay);
        console.log("  Oracle Name:    ", oracleName);
        console.log();

        vm.startBroadcast();

        L2Oracle oracle = new L2Oracle(
            L2_MESSENGER,
            l1Relay,
            oracleName
        );

        vm.stopBroadcast();

        console.log("********* Deployed L2Oracle *********");
        console.log("Address:         ", address(oracle));
        console.log("Messenger:       ", address(oracle.messenger()));
        console.log("L1 Relay:        ", oracle.l1Relay());
        console.log("Oracle Name:     ", oracle.description());
        console.log("Decimals:        ", oracle.decimals());
        console.log();
        console.log("NEXT STEP:");
        console.log("Deploy L1OracleRelay on mainnet:");
        console.log("  export L2_ORACLE_ADDRESS=", address(oracle));
        console.log("  forge script script/DeployWithCreate2.s.sol:DeployL1RelayCreate2 --rpc-url mainnet --broadcast --verify");
        console.log();
    }
}

/**
 * @title DeployL1RelayCreate2
 * @notice Step 3: Deploy L1OracleRelay on mainnet using CREATE2
 */
contract DeployL1RelayCreate2 is Script {

    bytes32 public constant SALT = keccak256("MASEER_L1_ORACLE_RELAY_V1");
    address public constant L1_MESSENGER = 0x866E82a600A1414e583f7F13623F1aC5d58b0Afa;

    function run() public {
        // Get configuration
        address l1Oracle = vm.envAddress("L1_ORACLE_ADDRESS");
        address l2Oracle = vm.envAddress("L2_ORACLE_ADDRESS");
        uint32 minGasLimit = uint32(vm.envOr("MIN_GAS_LIMIT", uint256(200000)));

        console.log("========= Deploying L1OracleRelay with CREATE2 =========");
        console.log();
        console.log("Configuration:");
        console.log("  Salt:           ", vm.toString(SALT));
        console.log("  L1 Oracle:      ", l1Oracle);
        console.log("  L1 Messenger:   ", L1_MESSENGER);
        console.log("  L2 Oracle:      ", l2Oracle);
        console.log("  Min Gas Limit:  ", minGasLimit);
        console.log();

        vm.startBroadcast();

        address deployer = msg.sender;

        // Generate the bytecode with actual L2Oracle address
        bytes memory bytecode = abi.encodePacked(
            type(L1OracleRelay).creationCode,
            abi.encode(l1Oracle, L1_MESSENGER, l2Oracle, minGasLimit)
        );

        // Predict the address
        bytes32 bytecodeHash = keccak256(bytecode);
        address predicted = _computeCreate2(SALT, bytecodeHash, deployer);

        console.log("Predicted Address:", predicted);

        // Deploy using CREATE2
        bytes32 salt = SALT;
        address deployed;
        assembly {
            deployed := create2(0, add(bytecode, 0x20), mload(bytecode), salt)
            if iszero(extcodesize(deployed)) {
                revert(0, 0)
            }
        }

        vm.stopBroadcast();

        require(deployed == predicted, "Deployed address does not match prediction!");

        L1OracleRelay relay = L1OracleRelay(deployed);

        console.log();
        console.log("********* Deployed L1OracleRelay *********");
        console.log("Address:         ", deployed);
        console.log("L1 Oracle:       ", address(relay.l1Oracle()));
        console.log("Messenger:       ", address(relay.messenger()));
        console.log("L2 Oracle:       ", relay.l2Oracle());
        console.log("Min Gas Limit:   ", relay.minGasLimit());
        console.log();
        console.log("VERIFICATION:");
        console.log("L2Oracle.l1Relay() should equal:", deployed);
        console.log();
        console.log("DEPLOYMENT COMPLETE!");
        console.log("To relay prices: cast send", deployed, "\"relayPrice()\" --value 0.001ether --rpc-url mainnet");
        console.log();
    }

    function _computeCreate2(
        bytes32 salt,
        bytes32 bytecodeHash,
        address deployer_
    ) internal pure returns (address) {
        bytes32 hash = keccak256(
            abi.encodePacked(bytes1(0xff), deployer_, salt, bytecodeHash)
        );
        return address(uint160(uint256(hash)));
    }
}
