// SPDX-License-Identifier: BUSL-1.1
pragma solidity ^0.8.13;

import {Test, console2} from "forge-std/Test.sol";
import {MaseerAggregatorLensScript} from "../../script/MaseerAggregatorLens.s.sol";
import {MockMaseerPrice} from "../mocks/MockMaseerPrice.sol";
import {ChainlinkAggregatorMock} from "../mocks/ChainlinkAggregatorMock.sol";
import {MaseerAggregatorLens, MaseerImplementation} from "../../src/MaseerAggregatorLens.sol";
import {MaseerProxy} from "maseer-one/MaseerProxy.sol";

contract MaseerAggregatorLensScriptTest is Test {
    // Real mainnet addresses
    address constant REAL_CANA_PIP = 0xE7c5c484A61Cc93A638F67906a9900d94b40FDA7;
    address constant REAL_USDT_USD_ORACLE = 0x3E7d1eAB13ad0104d2750B8863b489D65364e32D;
    address constant ON_CHAIN_BUD = 0xcF4f4eB6715e7C3d2Ef6cec3dFB9215cE865826b;
    address public pip;
    ChainlinkAggregatorMock public usdtUsdOracle;
    MaseerAggregatorLensScript public script;

    // Fork testing flag
    bool public useFork;

    function setUp() public {
        // Check if ETH_RPC_URL is set to determine if we should use fork testing
        try vm.envString("ETH_RPC_URL") returns (string memory rpcUrl) {
            if (bytes(rpcUrl).length > 0) {
                // Fork mainnet for real deployment testing
                vm.createFork(rpcUrl);
                vm.selectFork(0);
                useFork = true;
                pip = REAL_CANA_PIP;

                console2.log("Using mainnet fork with real contracts:");
                console2.log("CANA/USDT Pip:", pip);
                console2.log("USDT/USD Oracle:", REAL_USDT_USD_ORACLE);
            }
        } catch {
            useFork = false;
        }

        if (!useFork) {
            // Fallback to mock setup for local testing
            // Deploy mock pip at the script's hardcoded address
            MockMaseerPrice mockPip = new MockMaseerPrice();
            mockPip.setDecimals(6);
            mockPip.setPrice(1000000); // 1.0 CANA per USDT
            mockPip.setName("CANA/USD@Maseer");
            mockPip.rely(tx.origin);

            // Deploy mock pip at hardcoded address
            vm.etch(REAL_CANA_PIP, address(mockPip).code);

            // Set storage for the mock pip at hardcoded address
            vm.store(REAL_CANA_PIP, bytes32(uint256(0)), bytes32(uint256(1000000))); // _price
            vm.store(REAL_CANA_PIP, bytes32(uint256(1)), bytes32(uint256(6)));      // _decimals
            vm.store(REAL_CANA_PIP, bytes32(uint256(2)), "CANA/USD@Maseer");        // _name
            // Set wards mapping: give permission to tx.origin
            vm.store(REAL_CANA_PIP, keccak256(abi.encode(tx.origin, 3)), bytes32(uint256(1))); // _wards[tx.origin] = 1

            pip = REAL_CANA_PIP;

            // Deploy mock USDT/USD oracle at hardcoded address
            usdtUsdOracle = new ChainlinkAggregatorMock(8);
            usdtUsdOracle.setAnswer(100000000); // 1.0 USD in 8 decimals
            vm.etch(REAL_USDT_USD_ORACLE, address(usdtUsdOracle).code);

            // Set storage for the mock oracle based on ChainlinkAggregatorMock layout
            vm.store(REAL_USDT_USD_ORACLE, bytes32(uint256(0)), bytes32(uint256(100000000))); // Set answer to slot 0
            vm.store(REAL_USDT_USD_ORACLE, bytes32(uint256(1)), bytes32(uint256(8))); // Set _decimals to slot 1

            console2.log("Using mock contracts for local testing:");
            console2.log("Mock CANA/USDT Pip:", pip);
            console2.log("Mock USDT/USD Oracle:", REAL_USDT_USD_ORACLE);
        }

        script = new MaseerAggregatorLensScript();
    }

    function pokeDeployedLens() internal {
        address lensAddress = script.getLensAddress();
        MaseerAggregatorLens lens = MaseerAggregatorLens(lensAddress);

        if (useFork) {
            // For fork tests, use ON_CHAIN_BUD
            vm.prank(ON_CHAIN_BUD);
        } else {
            // For mock tests, give permission to this contract and poke
            MockMaseerPrice(pip).kiss(address(this));
            // Use this contract as the poker
        }
        lens.poke();
    }

    function _valid_CANAUSD_lens(address _lens) internal view {
        MaseerAggregatorLens lens = MaseerAggregatorLens(_lens);

        // Check basic configuration
        // NOTE: Description is set immutably in constructor
        assertEq(lens.description(), "CANA/USD@Maseer");
        assertEq(lens.decimals(), 8);
        assertEq(lens.version(), 1);
        assertEq(lens.pip(), pip);

        // Check price conversion works
        int256 currentPrice = lens.currentAnswer();
        if (!useFork) {
            assertEq(currentPrice, 100000000); // 1.0 CANA in 8 decimals for mock
        } else {
            // For fork testing, just verify price is positive and reasonable
            assertTrue(currentPrice > 0, "Price should be positive");
            console2.log("Live CANA/USD price:", uint256(currentPrice));
        }

        // Check oracle is not paused
        assertFalse(lens.paused());

        // Check latestRoundData works
        (uint80 roundId, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound) = lens.latestRoundData();
        // After script initial poke + pokeDeployedLens, current round is 2, so latestRoundData returns next round (3)
        assertEq(roundId, 3, "latestRoundData should return next round after poke");
        if (!useFork) {
            assertEq(answer, 100000000); // Mock price
        } else {
            assertTrue(answer > 0, "Answer should be positive");
            assertEq(answer, currentPrice); // Should match currentAnswer
        }
        assertTrue(startedAt > 0, "startedAt should be positive after poke");
        assertTrue(updatedAt > 0, "updatedAt should be positive after poke");
        assertEq(answeredInRound, 3, "answeredInRound should match roundId");
    }

    function _correct_access_control(address _lens) internal view {
        // Check proxy access control
        assertTrue(MaseerProxy(_lens).wardsProxy(script.AUTH()) == 1);
        assertTrue(MaseerProxy(_lens).wardsProxy(script.DEPLOYER()) == 0);

        // Check lens access control (delegates to pip)
        if (!useFork) {
            // For mock testing: DEPLOYER has wards permission on the pip from test setup,
            // but doesn't have bud permission (which is what matters for poke)
            assertTrue(MaseerAggregatorLens(_lens).lensWards(script.DEPLOYER()) == 1); // Has wards on pip
            assertTrue(MaseerAggregatorLens(_lens).bud(script.DEPLOYER()) == 0);        // No bud permission
        } else {
            // For fork testing: DEPLOYER doesn't have wards on real pip
            assertTrue(MaseerAggregatorLens(_lens).lensWards(script.DEPLOYER()) == 0); // No wards on real pip
            assertTrue(MaseerAggregatorLens(_lens).bud(script.DEPLOYER()) == 0);        // No bud permission

            // AUTH address should have wards permission on real pip
            assertTrue(MaseerAggregatorLens(_lens).lensWards(script.AUTH()) == 1);     // AUTH has wards on real pip
        }
    }

    function _test_chainlink_compatibility(address _lens) internal view {
        MaseerAggregatorLens lens = MaseerAggregatorLens(_lens);

        // Test that it implements required Chainlink functions
        assertTrue(lens.decimals() == 8);
        assertTrue(lens.version() > 0);
        // NOTE: Description is set immutably in constructor
        assertTrue(bytes(lens.description()).length > 0);

        // Test latestRoundData returns valid data
        (uint80 roundId, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound) = lens.latestRoundData();
        assertTrue(answer > 0);
        assertTrue(startedAt > 0);
        assertTrue(updatedAt > 0);
        assertEq(roundId, answeredInRound);

        // Test currentAnswer matches latestRoundData answer
        assertEq(lens.currentAnswer(), answer);
    }

    function test_script_deployment() public {
        script.run();
        pokeDeployedLens(); // Initialize with one poke

        address lensAddress = script.getLensAddress();
        assertTrue(lensAddress != address(0));

        _valid_CANAUSD_lens(lensAddress);
        _correct_access_control(lensAddress);
        _test_chainlink_compatibility(lensAddress);
    }

    function test_deployed_lens_price_conversion() public {
        script.run();
        pokeDeployedLens(); // Initialize with one poke

        address lensAddress = script.getLensAddress();
        MaseerAggregatorLens lens = MaseerAggregatorLens(lensAddress);

        if (!useFork) {
            // Test various price conversions with mock
            uint256[] memory testPrices = new uint256[](5);
            testPrices[0] = 750000;   // 0.75 GEM per USDT
            testPrices[1] = 1000000;  // 1.00 GEM per USDT
            testPrices[2] = 1350000;  // 1.35 GEM per USDT
            testPrices[3] = 1250000;  // 1.25 GEM per USDT
            testPrices[4] = 2000000;  // 2.00 GEM per USDT

            for (uint i = 0; i < testPrices.length; i++) {
                MockMaseerPrice(pip).setPrice(testPrices[i]);

                int256 expectedAnswer = int256(testPrices[i] * 100); // 6 to 8 decimal conversion
                assertEq(lens.currentAnswer(), expectedAnswer);

                (, int256 latestAnswer, , , ) = lens.latestRoundData();
                assertEq(latestAnswer, expectedAnswer);
            }
        } else {
            // Test real deployment functionality
            int256 currentPrice = lens.currentAnswer();
            (, int256 latestAnswer, , , ) = lens.latestRoundData();

            console2.log("Real-time CANA/USD conversion test:");
            console2.log("Current price:", uint256(currentPrice));
            console2.log("Latest round answer:", uint256(latestAnswer));

            // Verify consistency between current and latest
            assertEq(currentPrice, latestAnswer, "Current and latest prices should match");
            assertTrue(currentPrice > 0, "Price should be positive");
        }
    }

    function test_deployed_lens_poke_functionality() public {
        // Skip poke functionality test for fork since we don't have bud permissions
        if (useFork) {
            console2.log("Skipping poke test on fork - requires bud permissions on real pip");
            return;
        }

        script.run();

        address lensAddress = script.getLensAddress();
        MaseerAggregatorLens lens = MaseerAggregatorLens(lensAddress);

        // Initial state - script calls poke() during deployment, so current round should be 1
        assertEq(lens.currentRound(), 1);

        // Give pip bud permission to deployer for testing
        MockMaseerPrice(pip).kiss(address(this));

        // Test poke functionality - should increment from 1 to 2
        lens.poke();
        assertEq(lens.currentRound(), 2);

        // Test stored vs live data after poke
        (uint80 storedRoundId, int256 storedAnswer, , , ) = lens.getRoundData(1);
        assertEq(storedRoundId, 1);
        assertEq(storedAnswer, 100000000);

        // Change price and verify live vs stored difference
        MockMaseerPrice(pip).setPrice(1500000);

        // Stored data should remain the same
        (, int256 stillStoredAnswer, , , ) = lens.getRoundData(1);
        assertEq(stillStoredAnswer, 100000000);

        // Live data should reflect new price
        assertEq(lens.currentAnswer(), 150000000);
        (, int256 liveAnswer, , , ) = lens.latestRoundData();
        assertEq(liveAnswer, 150000000);
    }

    function test_deployed_lens_error_conditions() public {
        script.run();

        address lensAddress = script.getLensAddress();
        MaseerAggregatorLens lens = MaseerAggregatorLens(lensAddress);

        if (!useFork) {
            // Test oracle paused condition (only for mock)
            MockMaseerPrice(pip).setPrice(0);
            assertTrue(lens.paused());

            vm.expectRevert(MaseerAggregatorLens.OraclePaused.selector);
            lens.currentAnswer();

            vm.expectRevert(MaseerAggregatorLens.OraclePaused.selector);
            lens.latestRoundData();
        } else {
            // For fork, just verify oracle is not paused
            assertFalse(lens.paused(), "Real oracle should not be paused");
        }

        // Test invalid round access (works for both mock and fork)
        vm.expectRevert(MaseerAggregatorLens.InvalidRound.selector);
        lens.getRoundData(0);

        vm.expectRevert(MaseerAggregatorLens.InvalidRound.selector);
        lens.getRoundData(999);
    }


    function test_script_addresses_match() public {
        script.run();

        address lensFromGetter = script.getLensAddress();
        address lensFromScript = script.lensAddress();

        assertEq(lensFromGetter, lensFromScript);
        assertTrue(lensFromGetter != address(0));
    }

    function test_real_mainnet_integration() public {
        // Only run this test when using fork
        if (!useFork) {
            console2.log("Skipping mainnet integration test - requires ETH_RPC_URL");
            return;
        }

        script.run();
        pokeDeployedLens(); // Initialize with one poke

        address lensAddress = script.getLensAddress();
        MaseerAggregatorLens lens = MaseerAggregatorLens(lensAddress);

        console2.log("\\n=== Real Mainnet Integration Test ===");
        console2.log("Deployed lens at:", lensAddress);
        console2.log("Using real CANA/USDT pip:", pip);
        console2.log("Using real USDT/USD oracle:", REAL_USDT_USD_ORACLE);

        // Test all functionality with real data
        _valid_CANAUSD_lens(lensAddress);
        _correct_access_control(lensAddress);
        _test_chainlink_compatibility(lensAddress);

        // Log current real prices
        int256 canaUsdPrice = lens.currentAnswer();
        console2.log("Current CANA/USD price (8 decimals):", uint256(canaUsdPrice));
        console2.log("Current CANA/USD price (human readable):", uint256(canaUsdPrice) / 1e8, ".", (uint256(canaUsdPrice) % 1e8) / 1e6);

        console2.log("=== Integration test completed successfully ===");
    }

    function test_fork_vs_mock_consistency() public {
        // Test that demonstrates the difference between fork and mock testing
        console2.log("\\n=== Fork vs Mock Consistency Test ===");
        console2.log("Using fork:", useFork);
        console2.log("Pip address:", pip);
        console2.log("USDT/USD oracle:", REAL_USDT_USD_ORACLE);

        if (useFork) {
            console2.log("Testing against REAL mainnet contracts");
        } else {
            console2.log("Testing against MOCK contracts");
        }

        script.run();

        address lensAddress = script.getLensAddress();
        assertTrue(lensAddress != address(0), "Lens should be deployed");

        console2.log("Successfully deployed lens regardless of test mode");
    }
}
