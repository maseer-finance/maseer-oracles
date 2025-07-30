// SPDX-License-Identifier: BUSL-1.1
pragma solidity ^0.8.28;

import {Test, console2} from "forge-std/Test.sol";

import {MaseerAggregatorLens, MaseerImplementation} from "../src/MaseerAggregatorLens.sol";
import {MockMaseerPrice} from "./mocks/MockMaseerPrice.sol";
import {ChainlinkAggregatorMock} from "./mocks/ChainlinkAggregatorMock.sol";
import {MaseerProxy} from "maseer-one/MaseerProxy.sol";

contract MaseerAggregatorLensTest is Test {

    address             alice;
    address             bob;
    address             pipAuth;
    address             pipBud;
    address             usdtPip;
    address             pipImpl;
    ChainlinkAggregatorMock usdtUsdOracle;
    MaseerAggregatorLens lens;

    constructor () {
        alice  = makeAddr("alice");
        bob    = makeAddr("bob");

        pipAuth = makeAddr("pipAuth");
        pipBud  = makeAddr("pipBud");

        usdtPip = address(new MockMaseerPrice());
        MockMaseerPrice(usdtPip).setDecimals(6); // Set decimals before creating lens
        MockMaseerPrice(usdtPip).rely(pipAuth);
        MockMaseerPrice(usdtPip).kiss(pipBud);

        usdtUsdOracle = new ChainlinkAggregatorMock(8); // 8 decimals for USD pairs
        usdtUsdOracle.setAnswer(100000000); // 1.0 USD in 8 decimals

        pipImpl = address(new MaseerAggregatorLens(usdtPip, address(usdtUsdOracle)));
        lens = MaseerAggregatorLens(address(new MaseerProxy(pipImpl)));
        lens.deny(address(this));
    }

    function setUp() public {
        MockMaseerPrice(usdtPip).setDecimals(6);
        MockMaseerPrice(usdtPip).setPrice(1000000); // 1.0 in 6 decimals
    }

    // Constructor Tests
    function test_constructor_sets_pip() public view {
        assertEq(lens.pip(), usdtPip);
    }

    function test_constructor_sets_decimals() public view {
        assertEq(lens.decimals(), 8);
    }

    function test_constructor_sets_version() public view {
        assertEq(lens.version(), 1);
    }

    function test_constructor_reverts_wrong_decimals() public {
        address wrongPip = address(new MockMaseerPrice());
        MockMaseerPrice(wrongPip).setDecimals(18);
        vm.expectRevert(MaseerAggregatorLens.InvalidDecimals.selector);
        new MaseerAggregatorLens(wrongPip, address(usdtUsdOracle));
    }

    function test_constructor_sets_usdtUsdOracle() public view {
        assertEq(lens.usdtUsdOracle(), address(usdtUsdOracle));
    }

    // currentAnswer Tests
    function test_currentAnswer_returns_converted_price() public view {
        // GEM/USDT: 1.0 (6 decimals), USDT/USD: 1.0 (8 decimals) -> GEM/USD: 1.0 (8 decimals)
        assertEq(lens.currentAnswer(), 100000000);
    }

    function test_currentAnswer_converts_different_values() public {
        MockMaseerPrice(usdtPip).setPrice(1500000); // 1.5 GEM/USDT in 6 decimals
        // 1.5 GEM/USDT * 1.0 USDT/USD = 1.5 GEM/USD in 8 decimals
        assertEq(lens.currentAnswer(), 150000000);

        MockMaseerPrice(usdtPip).setPrice(500000); // 0.5 GEM/USDT in 6 decimals
        // 0.5 GEM/USDT * 1.0 USDT/USD = 0.5 GEM/USD in 8 decimals
        assertEq(lens.currentAnswer(), 50000000);
    }

    function test_currentAnswer_reverts_when_paused() public {
        MockMaseerPrice(usdtPip).setPrice(0);
        vm.expectRevert(MaseerAggregatorLens.OraclePaused.selector);
        lens.currentAnswer();
    }

    // latestRoundData Tests
    function test_latestRoundData_returns_correct_data() public view {
        // Should work even with uninitialized storage (round 0)
        (
            uint80 roundId,
            int256 answer,
            uint256 startedAt,
            uint256 updatedAt,
            uint80 answeredInRound
        ) = lens.latestRoundData();

        assertEq(roundId, 0); // Uninitialized storage
        assertEq(answer, 100000000); // 1.0 in 8 decimals (live price)
        assertEq(startedAt, block.timestamp); // Uses current timestamp when uninitialized
        assertEq(updatedAt, block.timestamp);
        assertEq(answeredInRound, 0);
    }

    function test_latestRoundData_reverts_when_paused() public {
        MockMaseerPrice(usdtPip).setPrice(0);
        vm.expectRevert(MaseerAggregatorLens.OraclePaused.selector);
        lens.latestRoundData();
    }

    function test_latestRoundData_uses_poke_timestamp() public {
        vm.prank(pipBud);
        lens.poke();

        uint256 pokeTime = block.timestamp;

        vm.warp(block.timestamp + 100);

        (, , uint256 startedAt, uint256 updatedAt, ) = lens.latestRoundData();
        assertEq(startedAt, pokeTime);
        assertEq(updatedAt, pokeTime);
    }

    // poke Tests
    function test_poke_updates_round_and_timestamp() public {
        // Initialize first
        vm.prank(pipBud);
        lens.poke();

        uint80 initialRound = lens.currentRound();

        vm.prank(pipBud);
        lens.poke();

        assertEq(lens.currentRound(), initialRound + 1);
    }

    function test_poke_emits_event() public {
        vm.expectEmit(true, true, true, true);
        emit MaseerAggregatorLens.Poke(100000000, block.timestamp, 1);

        vm.prank(pipBud);
        lens.poke();
    }

    function test_poke_reverts_unauthorized() public {
        vm.expectRevert(abi.encodeWithSelector(MaseerImplementation.NotAuthorized.selector, alice));
        vm.prank(alice);
        lens.poke();
    }

    function test_poke_reverts_when_pip_zero() public {
        MockMaseerPrice(usdtPip).setPrice(0);
        vm.expectRevert(MaseerAggregatorLens.OraclePaused.selector);
        vm.prank(pipBud);
        lens.poke();
    }

    // getRoundData Tests
    function test_getRoundData_current_round() public {
        // Initialize storage first
        vm.prank(pipBud);
        lens.poke();

        (
            uint80 roundId,
            int256 answer,
            ,
            ,
            uint80 answeredInRound
        ) = lens.getRoundData(1);

        assertEq(roundId, 1);
        assertEq(answer, 100000000);
        assertEq(answeredInRound, 1);
    }

    function test_getRoundData_after_poke() public {
        // First poke to initialize
        vm.prank(pipBud);
        lens.poke();

        // Second poke to increment round
        vm.prank(pipBud);
        lens.poke();

        (
            uint80 roundId,
            int256 answer,
            ,
            ,
            uint80 answeredInRound
        ) = lens.getRoundData(2);

        assertEq(roundId, 2);
        assertEq(answer, 100000000);
        assertEq(answeredInRound, 2);
    }

    function test_getRoundData_reverts_invalid_round() public {
        vm.expectRevert(MaseerAggregatorLens.InvalidRound.selector);
        lens.getRoundData(0);

        vm.expectRevert(MaseerAggregatorLens.InvalidRound.selector);
        lens.getRoundData(999);
    }

    // file Tests
    function test_file_sets_name() public {
        vm.prank(pipAuth);
        lens.file("name", bytes32("TEST_ORACLE"));

        assertEq(lens.description(), "TEST_ORACLE");
    }

    function test_file_reverts_unauthorized() public {
        vm.expectRevert(abi.encodeWithSelector(MaseerImplementation.NotAuthorized.selector, alice));
        vm.prank(alice);
        lens.file("name", bytes32("TEST"));
    }

    function test_file_reverts_unrecognized_param() public {
        vm.expectRevert(abi.encodeWithSelector(MaseerImplementation.UnrecognizedParam.selector, bytes32("invalid")));
        vm.prank(pipAuth);
        lens.file("invalid", bytes32("invalid"));
    }

    // Access Control Tests
    function test_lensWards() public view {
        assertEq(lens.lensWards(pipAuth), 1);
        assertEq(lens.lensWards(alice), 0);
    }

    function test_bud() public view {
        assertEq(lens.bud(pipBud), 1);
        assertEq(lens.bud(alice), 0);
    }

    // Utility Tests
    function test_paused() public {
        assertEq(lens.paused(), false);

        MockMaseerPrice(usdtPip).setPrice(0);
        assertEq(lens.paused(), true);
    }

    function test_description_default() public view {
        assertEq(lens.description(), "");
    }

    // Visual Confirmation Test for GEMUSD
    function test_GEMUSD_price_conversion_visual() public {
        // Set oracle name to GEMUSD
        vm.prank(pipAuth);
        lens.file("name", bytes32("GEMUSD"));

        // Test various GEM/USDT prices in 6 decimals (pip uses 6 decimals to match USDT)
        // USDT/USD oracle is set to 1.0 in constructor
        uint256[] memory testPrices = new uint256[](5);
        testPrices[0] = 750000;   // 0.75 GEM per USDT
        testPrices[1] = 1000000;  // 1.00 GEM per USDT (parity)
        testPrices[2] = 1350000;  // 1.35 GEM per USDT
        testPrices[3] = 1250000;  // 1.25 GEM per USDT
        testPrices[4] = 500000;   // 0.50 GEM per USDT

        console2.log("=== GEMUSD Oracle Price Conversion Test ===");
        console2.log("Oracle Name:", lens.description());
        console2.log("Source: GEM/USDT pip (6 decimals) * USDT/USD oracle -> GEM/USD aggregator (8 decimals)");
        console2.log("USDT/USD Rate: 1.00 (from mock oracle)");
        console2.log("");

        for (uint i = 0; i < testPrices.length; i++) {
            MockMaseerPrice(usdtPip).setPrice(testPrices[i]);

            // Get pip data
            uint256 pipPrice = MockMaseerPrice(usdtPip).read();

            // Get aggregator data
            int256 aggregatorPrice = lens.currentAnswer();

            console2.log("--- Test Case", i + 1, "---");
            console2.log("GEM/USDT Price (6 decimals):", pipPrice);
            console2.log("GEM/USDT = ", pipPrice, "/ 1000000");
            console2.log("GEM/USD Price (8 decimals):", uint256(aggregatorPrice));
            console2.log("GEM/USD = ", uint256(aggregatorPrice), "/ 100000000");
            console2.log("Conversion: GEM/USDT * USDT/USD * scaling");
            console2.log("Expected:", pipPrice * 100, "(when USDT/USD = 1.0)");
            console2.log("Actual:", uint256(aggregatorPrice));
            console2.log("");

            // Verify conversion is correct (pipPrice * 1.0 USDT/USD * 100 scaling)
            assertEq(uint256(aggregatorPrice), pipPrice * 100);
        }

        console2.log("=== All GEMUSD conversions verified ===");
    }

    // Fuzz Tests
    function testFuzz_currentAnswer_decimal_conversion(uint256 price) public {
        // With prb-math mulDiv, we can safely test much larger values without overflow concerns
        // The mulDiv function provides 512-bit precision and automatic overflow protection
        // We can now test up to very large but realistic price ranges
        // Upper bound: 1e30 (represents 1 trillion tokens in 6 decimals - extreme but mathematically safe)
        price = bound(price, 1, 1e30);

        MockMaseerPrice(usdtPip).setPrice(price);
        int256 expected = int256(price * 100); // Expected conversion when USDT/USD = 1.0

        assertEq(lens.currentAnswer(), expected);
    }

    function testFuzz_latestRoundData_consistent_with_currentAnswer(uint256 price) public {
        // Now we can safely test much larger price ranges with mulDiv protection
        price = bound(price, 1, 1e30);

        MockMaseerPrice(usdtPip).setPrice(price);

        vm.prank(pipBud);
        lens.poke();

        int256 currentAnswer = lens.currentAnswer();
        (, int256 latestAnswer, , , ) = lens.latestRoundData();

        assertEq(currentAnswer, latestAnswer);
    }

    function testFuzz_poke_increments_rounds(uint8 numPokes) public {
        numPokes = uint8(bound(numPokes, 1, 50)); // Reasonable number of pokes

        vm.startPrank(pipBud);

        for (uint8 i = 0; i < numPokes; i++) {
            lens.poke();
        }

        vm.stopPrank();

        assertEq(lens.currentRound(), numPokes);
    }

    function testFuzz_price_scaling_precision(uint256 price) public {
        // Test precision at different price ranges - now we can test much larger values
        price = bound(price, 1, 1e24); // Up to 1 trillion tokens in 6 decimals

        MockMaseerPrice(usdtPip).setPrice(price);

        int256 result = lens.currentAnswer();

        // Should always be exactly price * 100
        assertEq(result, int256(price * 100));

        // Should never be zero for non-zero input
        assertTrue(result > 0);
    }

    function testFuzz_getRoundData_valid_rounds(uint8 numRounds, uint8 queryRound) public {
        numRounds = uint8(bound(numRounds, 1, 10));
        queryRound = uint8(bound(queryRound, 1, numRounds));

        vm.startPrank(pipBud);

        for (uint8 i = 0; i < numRounds; i++) {
            lens.poke();
        }

        vm.stopPrank();

        (uint80 roundId, , , , uint80 answeredInRound) = lens.getRoundData(queryRound);

        assertEq(roundId, queryRound);
        assertEq(answeredInRound, queryRound);
    }

    function testFuzz_access_control_unauthorized(address unauthorizedUser) public {
        vm.assume(unauthorizedUser != pipAuth);
        vm.assume(unauthorizedUser != pipBud);
        vm.assume(unauthorizedUser != address(0));
        vm.assume(unauthorizedUser != address(this));

        // Also ensure the address doesn't have any permissions on the pip
        vm.assume(MockMaseerPrice(usdtPip).wards(unauthorizedUser) == 0);
        vm.assume(MockMaseerPrice(usdtPip).bud(unauthorizedUser) == 0);

        // Test poke access control
        vm.expectRevert(abi.encodeWithSelector(MaseerImplementation.NotAuthorized.selector, unauthorizedUser));
        vm.prank(unauthorizedUser);
        lens.poke();

        // Test file access control
        vm.expectRevert(abi.encodeWithSelector(MaseerImplementation.NotAuthorized.selector, unauthorizedUser));
        vm.prank(unauthorizedUser);
        lens.file("name", bytes32("TEST"));
    }

    function testFuzz_large_price_values(uint256 price) public {
        // Test with very large prices - prb-math mulDiv handles extreme values safely
        // We can now test astronomical price ranges that would overflow naive multiplication
        price = bound(price, 1e18, 1e36); // From 1 trillion to 1 octillion in 6 decimals

        MockMaseerPrice(usdtPip).setPrice(price);

        // Should not revert on large values
        int256 result = lens.currentAnswer();
        assertTrue(result > 0);
        assertEq(result, int256(price * 100));
    }

    function testFuzz_timestamp_consistency(uint256 timeWarp) public {
        timeWarp = bound(timeWarp, 1, 365 days);

        vm.warp(timeWarp);

        vm.prank(pipBud);
        lens.poke();

        (, , uint256 startedAt, uint256 updatedAt, ) = lens.latestRoundData();

        assertEq(startedAt, timeWarp);
        assertEq(updatedAt, timeWarp);
        assertEq(startedAt, updatedAt);
    }

    // USDT/USD Conversion Tests
    function test_usdtUsd_conversion_when_1_to_1() public view {
        // USDT/USD = 1.0 (100000000 in 8 decimals)
        // GEM/USDT = 1.0 (1000000 in 6 decimals)
        // Expected: GEM/USD = 1.0 (100000000 in 8 decimals)
        assertEq(lens.currentAnswer(), 100000000);
    }

    function test_usdtUsd_conversion_when_usdt_depegged() public {
        // Test when USDT depegs to $0.95
        usdtUsdOracle.setAnswer(95000000); // 0.95 in 8 decimals
        MockMaseerPrice(usdtPip).setPrice(1000000); // 1.0 GEM/USDT in 6 decimals

        // Expected: 1.0 GEM/USDT * 0.95 USDT/USD = 0.95 GEM/USD
        // In 8 decimals: 95000000
        assertEq(lens.currentAnswer(), 95000000);
    }

    function test_usdtUsd_conversion_when_usdt_premium() public {
        // Test when USDT trades at a premium: $1.02
        usdtUsdOracle.setAnswer(102000000); // 1.02 in 8 decimals
        MockMaseerPrice(usdtPip).setPrice(1000000); // 1.0 GEM/USDT in 6 decimals

        // Expected: 1.0 GEM/USDT * 1.02 USDT/USD = 1.02 GEM/USD
        // In 8 decimals: 102000000
        assertEq(lens.currentAnswer(), 102000000);
    }

    function test_usdtUsd_conversion_complex_scenario() public {
        // Test with realistic prices
        usdtUsdOracle.setAnswer(99800000); // USDT = $0.998
        MockMaseerPrice(usdtPip).setPrice(1250000); // 1.25 GEM/USDT

        // Expected: 1.25 GEM/USDT * 0.998 USDT/USD = 1.2475 GEM/USD
        // Calculation: 1250000 * 99800000 * 100 / 100000000 = 124750000
        assertEq(lens.currentAnswer(), 124750000);
    }

    function test_usdtUsd_conversion_reverts_negative_price() public {
        usdtUsdOracle.setAnswer(-100000000); // Negative price
        vm.expectRevert(MaseerAggregatorLens.InvalidUsdtUsdPrice.selector);
        lens.currentAnswer();
    }

    function test_usdtUsd_conversion_reverts_zero_price() public {
        usdtUsdOracle.setAnswer(0); // Zero price
        vm.expectRevert(MaseerAggregatorLens.InvalidUsdtUsdPrice.selector);
        lens.currentAnswer();
    }

    function test_usdtUsd_different_decimals() public {
        // Test with a USDT/USD oracle that has 6 decimals instead of 8
        ChainlinkAggregatorMock oracle6Dec = new ChainlinkAggregatorMock(6);
        oracle6Dec.setAnswer(1000000); // 1.0 in 6 decimals

        MaseerAggregatorLens lens6Dec = new MaseerAggregatorLens(usdtPip, address(oracle6Dec));

        MockMaseerPrice(usdtPip).setPrice(1000000); // 1.0 GEM/USDT

        // Calculation: 1000000 * 1000000 * 100 / 1000000 = 100000000
        assertEq(lens6Dec.currentAnswer(), 100000000);
    }

    function test_visual_conversion_with_depegging() public {
        console2.log("=== USDT/USD Conversion Test ===");

        // Test scenario 1: Normal peg
        usdtUsdOracle.setAnswer(100000000); // 1.00 USD
        MockMaseerPrice(usdtPip).setPrice(1500000); // 1.50 GEM/USDT
        console2.log("Scenario 1 - Normal peg:");
        console2.log("GEM/USDT: 1.50, USDT/USD: 1.00");
        console2.log("Expected GEM/USD: 1.50");
        console2.log("Actual GEM/USD:", uint256(lens.currentAnswer()) / 1e8, ".", uint256(lens.currentAnswer()) % 1e8);

        // Test scenario 2: USDT depeg
        usdtUsdOracle.setAnswer(95000000); // 0.95 USD
        console2.log("\nScenario 2 - USDT Depeg:");
        console2.log("GEM/USDT: 1.50, USDT/USD: 0.95");
        console2.log("Expected GEM/USD: 1.425");
        console2.log("Actual GEM/USD:", uint256(lens.currentAnswer()) / 1e8, ".", uint256(lens.currentAnswer()) % 1e8);

        console2.log("=== Conversion Test Complete ===");
    }

    // Enhanced Fuzz Tests leveraging mulDiv safety
    function testFuzz_extreme_mulDiv_safety(uint256 gemUsdtPrice, int256 usdtUsdPrice) public {
        // Test extreme combinations that would definitely overflow naive multiplication
        // but should be handled safely by prb-math mulDiv

        // Bound to realistic but extreme ranges
        gemUsdtPrice = bound(gemUsdtPrice, 1e15, 1e30); // Very large GEM/USDT prices
        usdtUsdPrice = bound(usdtUsdPrice, 1e6, 1e12); // USDT from $0.01 to $10,000

        usdtUsdOracle.setAnswer(usdtUsdPrice);
        MockMaseerPrice(usdtPip).setPrice(gemUsdtPrice);

        // This should not revert even with astronomical values
        int256 result = lens.currentAnswer();
        assertTrue(result > 0, "Should handle extreme value combinations safely");

        // Verify precision is maintained by checking it's greater than base price
        assertTrue(uint256(result) >= gemUsdtPrice, "Result should be at least the base GEM/USDT price");
    }

    function testFuzz_mulDiv_vs_naive_precision(uint256 price) public {
        // Test that mulDiv maintains precision compared to naive calculation
        // Use moderate values where both approaches work to compare accuracy
        price = bound(price, 1e6, 1e15); // Large enough to be meaningful, small enough for naive calc

        MockMaseerPrice(usdtPip).setPrice(price);
        usdtUsdOracle.setAnswer(99500000); // USDT slightly below $1

        int256 mulDivResult = lens.currentAnswer();

        // Calculate expected result manually (this would overflow for larger values)
        uint256 naiveResult = (price * 99500000 * 100) / 100000000;

        assertEq(uint256(mulDivResult), naiveResult, "mulDiv should match naive calculation for safe values");
    }
}
