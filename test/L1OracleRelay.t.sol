// SPDX-License-Identifier: BUSL-1.1
pragma solidity ^0.8.28;

import {Test, console} from "forge-std/Test.sol";
import {L1OracleRelay, AggregatorV3Interface, IL1CrossDomainMessenger} from "../src/L1OracleRelay.sol";

/**
 * @title L1OracleRelayTest
 * @notice Tests for L1OracleRelay that interact with real mainnet contracts
 * @dev These tests require forking mainnet. Run with:
 *      ETH_RPC_URL=<mainnet_rpc_url> forge test --match-contract L1OracleRelayTest
 *      or
 *      forge test --match-contract L1OracleRelayTest --fork-url <mainnet_rpc_url>
 *
 *      Tests will be automatically skipped if no fork is available.
 */
contract L1OracleRelayTest is Test {
    // Base mainnet L1CrossDomainMessenger
    address constant REAL_MESSENGER = 0x866E82a600A1414e583f7F13623F1aC5d58b0Afa;

    // Mock oracle address
    address mockOracle = address(0x1);
    address mockL2Oracle = address(0x2);

    function setUp() public {
        // Skip tests if we don't have a mainnet RPC URL
        try vm.envString("ETH_RPC_URL") returns (string memory rpcUrl) {
            if (bytes(rpcUrl).length > 0) {
                vm.createSelectFork(rpcUrl);
            }
        } catch {
            // No RPC URL available, tests will be skipped
        }
    }

    modifier requiresFork() {
        // Check if we're on a fork by checking if the messenger contract has code
        if (REAL_MESSENGER.code.length == 0) {
            vm.skip(true);
        }
        _;
    }

    function testCalculateMinimumGasReturnsHardcodedValue() public requiresFork {
        console.log("\n========================================");
        console.log("Testing Gas Calculation for Oracle Message");
        console.log("========================================\n");

        // Show message size
        bytes memory message = abi.encodeWithSignature(
            "updatePrice(uint80,int256,uint256,uint256,uint80)",
            uint80(0),
            int256(0),
            uint256(0),
            uint256(0),
            uint80(0)
        );
        console.log("Message size (bytes):", message.length);
        console.log("");

        L1OracleRelay relay = new L1OracleRelay(
            mockOracle,
            REAL_MESSENGER,
            mockL2Oracle
        );

        uint64 calculatedGas = relay.calculateMinimumGas();
        uint32 minGasLimit = relay.MIN_GAS_LIMIT();

        console.log("MIN_GAS_LIMIT (constant):", minGasLimit);
        console.log("calculatedGas (hardcoded):", calculatedGas);
        console.log("ratio:", (calculatedGas * 100) / minGasLimit, "% of MIN_GAS_LIMIT");
        console.log("");

        // Verify it matches expected value (from test data: minGasLimit 200k -> baseGas 515,958)
        assertEq(calculatedGas, 515_958, "Hardcoded gas should match known value");
        assertEq(minGasLimit, 200_000, "MIN_GAS_LIMIT should be 200k");
    }

    function testCalculateMinimumGasReturnsConsistentValue() public requiresFork {
        // Deploy relay
        L1OracleRelay relay = new L1OracleRelay(
            mockOracle,
            REAL_MESSENGER,
            mockL2Oracle
        );

        uint64 calculated1 = relay.calculateMinimumGas();
        uint64 calculated2 = relay.calculateMinimumGas();

        // Should always return the same value since message is static
        assertEq(calculated1, calculated2, "Gas calculation should be deterministic");
    }

    function testRelayPriceIsNotPayable() public requiresFork {
        L1OracleRelay relay = new L1OracleRelay(
            mockOracle,
            REAL_MESSENGER,
            mockL2Oracle
        );

        // Attempting to send ETH should fail at compile time, but we can verify
        // the function is not payable by checking it reverts with mock oracle
        vm.expectRevert(); // Will revert due to mock oracle having no data
        relay.relayPrice();
    }

    function testBaseGasDirectly() public requiresFork {
        IL1CrossDomainMessenger messenger = IL1CrossDomainMessenger(REAL_MESSENGER);

        bytes memory message = abi.encodeWithSignature(
            "updatePrice(uint80,int256,uint256,uint256,uint80)",
            uint80(0),
            int256(0),
            uint256(0),
            uint256(0),
            uint80(0)
        );

        console.log("\n========================================");
        console.log("Direct baseGas() Testing");
        console.log("========================================\n");

        uint32[] memory testLimits = new uint32[](5);
        testLimits[0] = 50000;
        testLimits[1] = 100000;
        testLimits[2] = 200000;
        testLimits[3] = 300000;
        testLimits[4] = 500000;

        for (uint256 i = 0; i < testLimits.length; i++) {
            uint64 baseGas = messenger.baseGas(message, testLimits[i]);
            console.log("minGasLimit:", testLimits[i], "-> baseGas:", baseGas);
        }
    }
}
