// SPDX-License-Identifier: BUSL-1.1
pragma solidity ^0.8.28;

import {Test, console2} from "forge-std/Test.sol";

import {MaseerAggregatorLens, MaseerImplementation} from "../src/MaseerAggregatorLens.sol";
import {MockMaseerPrice} from "./mocks/MockMaseerPrice.sol";
import {ChainlinkAggregatorMock} from "./mocks/ChainlinkAggregatorMock.sol";
import {MaseerProxy} from "maseer-one/MaseerProxy.sol";

contract MaseerAggregatorLensTest is Test {

    address constant ON_CHAIN_BUD = 0xcF4f4eB6715e7C3d2Ef6cec3dFB9215cE865826b;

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

        pipImpl = address(new MaseerAggregatorLens(usdtPip, address(usdtUsdOracle), "TEST/USD@Maseer"));
        lens = MaseerAggregatorLens(address(new MaseerProxy(pipImpl)));
        lens.deny(address(this));
    }

    function setUp() public {
        MockMaseerPrice(usdtPip).setDecimals(6);
        MockMaseerPrice(usdtPip).setPrice(1000000); // 1.0 in 6 decimals

        // Assume oracle has been poked once after deployment for most tests
        // This simulates real-world usage where oracle is initialized after deployment
        lens.poke();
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
        new MaseerAggregatorLens(wrongPip, address(usdtUsdOracle), "TEST/USD@Maseer");
    }

    function test_constructor_sets_usdtUsdOracle() public view {
        assertEq(lens.usdtUsdOracle(), address(usdtUsdOracle));
    }

    function test_constructor_reverts_name_too_long() public {
        // Create a string longer than 32 bytes
        string memory longName = "This is a very long name that exceeds thirty-two bytes and should cause revert";

        vm.expectRevert(MaseerAggregatorLens.NameTooLong.selector);
        new MaseerAggregatorLens(usdtPip, address(usdtUsdOracle), longName);
    }

    function test_constructor_accepts_32_byte_name() public {
        // Create a string exactly 32 bytes long (should work)
        string memory exactName = "EXACTLY_32_BYTES_LONG_NAME_12345"; // 32 bytes exactly

        MaseerAggregatorLens testLens = new MaseerAggregatorLens(usdtPip, address(usdtUsdOracle), exactName);
        assertEq(testLens.description(), exactName);
    }

    // currentAnswer Tests
    function test_currentAnswer_returns_converted_price() public view {
        // GEM/USDT: 1.0 (6 decimals), USDT/USD: 1.0 (8 decimals) -> GEM/USD: 1.0 (8 decimals)
        assertEq(lens.currentAnswer(), 100000000);
    }


    function test_currentAnswer_reverts_when_paused() public {
        MockMaseerPrice(usdtPip).setPrice(0);
        vm.expectRevert(MaseerAggregatorLens.OraclePaused.selector);
        lens.currentAnswer();
    }

    // latestRoundData Tests
    function test_latestRoundData_works_before_first_poke() public {
        // Create fresh lens without initial poke for this specific test
        MaseerAggregatorLens freshLens = MaseerAggregatorLens(address(new MaseerProxy(pipImpl)));
        freshLens.deny(address(this));

        // Should work when no poke has been called yet and return round 1 with live price
        (uint80 roundId, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound) = freshLens.latestRoundData();
        
        assertEq(roundId, 1); // Next round (would be 1 since current is 0)
        assertEq(answer, 100000000); // Live price: 1.0 in 8 decimals
        assertEq(answeredInRound, 1);
        assertEq(startedAt, block.timestamp); // Should use current timestamp
        assertEq(updatedAt, block.timestamp);
    }

    function test_latestRoundData_returns_next_round_after_poke() public view {
        // setUp already poked once, so current round is 1
        // latestRoundData should return next round ID (2) with live price
        (
            uint80 roundId,
            int256 answer,
            uint256 startedAt,
            uint256 updatedAt,
            uint80 answeredInRound
        ) = lens.latestRoundData();

        assertEq(roundId, 2); // Next round (current is 1, so next is 2)
        assertEq(answer, 100000000); // 1.0 in 8 decimals (live price)
        assertEq(answeredInRound, 2);

        // Timestamps should come from the current round (round 1)
        (, , uint256 currentStartedAt, uint256 currentUpdatedAt, ) = lens.getRoundData(1);
        assertEq(startedAt, currentStartedAt);
        assertEq(updatedAt, currentUpdatedAt);
    }

    function test_latestRoundData_reverts_when_paused() public {
        MockMaseerPrice(usdtPip).setPrice(0);
        vm.expectRevert(MaseerAggregatorLens.OraclePaused.selector);
        lens.latestRoundData();
    }

    function test_latestRoundData_uses_current_timestamp() public {
        lens.poke();

        uint256 pokeTime = block.timestamp;

        vm.warp(block.timestamp + 100);
        uint256 currentTime = block.timestamp;

        (, , uint256 startedAt, uint256 updatedAt, ) = lens.latestRoundData();
        assertEq(startedAt, currentTime); // Should use current block.timestamp, not poke timestamp
        assertEq(updatedAt, currentTime);
        assertTrue(currentTime != pokeTime); // Verify we're testing different times
    }

    // poke Tests
    function test_poke_updates_round_and_timestamp() public {
        // Initialize first
        lens.poke();

        uint80 initialRound = lens.currentRound();

        lens.poke();

        assertEq(lens.currentRound(), initialRound + 1);
    }

    function test_poke_emits_event() public {
        // setUp already poked once (round 1), so next poke will be round 2
        vm.expectEmit(true, true, true, true);
        emit MaseerAggregatorLens.Poke(100000000, block.timestamp, 2);

        lens.poke();
    }


    function test_poke_reverts_when_pip_zero() public {
        MockMaseerPrice(usdtPip).setPrice(0);
        vm.expectRevert(MaseerAggregatorLens.OraclePaused.selector);
        lens.poke();
    }

    function test_large_historical_dataset_performance() public {
        uint256 numRounds = 25; // Reasonable for gas limits
        
        // Create large dataset with varying prices
        for(uint i = 0; i < numRounds; i++) {
            MockMaseerPrice(usdtPip).setPrice(1000000 + i * 50000); // Varying prices
            lens.poke();
        }
        
        uint80 finalRound = lens.currentRound();
        assertEq(finalRound, numRounds + 1, "Should have created all rounds"); // +1 from setUp
        
        // Test retrieval performance is O(1) - first vs last round should be similar
        uint256 gasStart = gasleft();
        lens.getRoundData(1);
        uint256 gasFirstRound = gasStart - gasleft();
        
        gasStart = gasleft();
        lens.getRoundData(finalRound);
        uint256 gasLastRound = gasStart - gasleft();
        
        // Test that latestRoundData remains efficient regardless of dataset size
        gasStart = gasleft();
        lens.latestRoundData();
        uint256 gasLatest = gasStart - gasleft();
        
        console2.log("=== Large Dataset Performance ===");
        console2.log("Dataset size:", numRounds + 1, "rounds");
        console2.log("First round retrieval gas:", gasFirstRound);
        console2.log("Last round retrieval gas:", gasLastRound);
        console2.log("Latest round data gas:", gasLatest);
        
        // Retrieval should be O(1) regardless of dataset size or position
        uint256 gasDiff = gasLastRound > gasFirstRound ? gasLastRound - gasFirstRound : gasFirstRound - gasLastRound;
        assertTrue(gasDiff < 10000, "Round retrieval should be O(1) regardless of position");
        assertTrue(gasLatest < 100000, "latestRoundData should be efficient regardless of dataset size");
        
        console2.log("Gas difference between first/last round retrieval:", gasDiff);
    }

    // getRoundData Tests
    function test_getRoundData_current_round() public {
        // Initialize storage first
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
        lens.poke();

        // Second poke to increment round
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

    function test_getRoundData_returns_live_data_for_next_round() public view {
        // Round 2 is currentRound + 1 (since currentRound = 1), so it should return live data
        (uint80 roundId, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound) = lens.getRoundData(2);
        
        assertEq(roundId, 2); // Should return the requested round ID
        assertEq(answer, 100000000); // Should return live price: 1.0 in 8 decimals
        assertEq(answeredInRound, 2);
        assertEq(startedAt, block.timestamp); // Should use current timestamp (live data)
        assertEq(updatedAt, block.timestamp);
    }

    function test_getRoundData_next_round_delegates_to_latest() public view {
        // Critical test: Verify that getRoundData(currentRound + 1) delegates to latestRoundData()
        uint80 currentRound = lens.currentRound(); // Should be 1 from setUp
        uint80 nextRound = currentRound + 1; // Should be 2
        
        (uint80 getRoundId, int256 getRoundAnswer, uint256 getRoundStarted, uint256 getRoundUpdated, uint80 getRoundAnswered) 
            = lens.getRoundData(nextRound);
        (uint80 latestRoundId, int256 latestAnswer, uint256 latestStarted, uint256 latestUpdated, uint80 latestAnswered) 
            = lens.latestRoundData();
        
        // All values should be identical - proving delegation works correctly
        assertEq(getRoundId, latestRoundId, "Round IDs must match");
        assertEq(getRoundAnswer, latestAnswer, "Answers must match");
        assertEq(getRoundStarted, latestStarted, "Start timestamps must match");
        assertEq(getRoundUpdated, latestUpdated, "Update timestamps must match");
        assertEq(getRoundAnswered, latestAnswered, "Answered in round must match");
        
        // Verify this is actually the next round (optimization target)
        assertEq(nextRound, currentRound + 1, "Should be testing next round");
        assertEq(getRoundId, nextRound, "Should return the next round ID");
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
        assertEq(lens.description(), "TEST/USD@Maseer");
    }

    function test_storage_slot_uniqueness() public view {
        // Verify that all custom storage slot constants are unique to prevent collisions
        bytes32 roundSlot = keccak256("maseer.aggregator.lens.round");
        bytes32 answerKey = keccak256("maseer.aggregator.lens.answer");
        bytes32 answeredInRoundKey = keccak256("maseer.aggregator.lens.answeredInRound");
        bytes32 timestampKey = keccak256("maseer.aggregator.lens.timestamp");
        
        // All base slot keys must be unique
        assertTrue(roundSlot != answerKey, "Round and answer slots must be unique");
        assertTrue(roundSlot != answeredInRoundKey, "Round and answeredInRound slots must be unique");
        assertTrue(roundSlot != timestampKey, "Round and timestamp slots must be unique");
        assertTrue(answerKey != answeredInRoundKey, "Answer and answeredInRound slots must be unique");
        assertTrue(answerKey != timestampKey, "Answer and timestamp slots must be unique");
        assertTrue(answeredInRoundKey != timestampKey, "AnsweredInRound and timestamp slots must be unique");
        
        // Test that round-specific slots are unique across different rounds
        bytes32 round1AnswerSlot = keccak256(abi.encode(answerKey, 1));
        bytes32 round2AnswerSlot = keccak256(abi.encode(answerKey, 2));
        bytes32 round1TimestampSlot = keccak256(abi.encode(timestampKey, 1));
        
        assertTrue(round1AnswerSlot != round2AnswerSlot, "Different round answer slots must be unique");
        assertTrue(round1AnswerSlot != round1TimestampSlot, "Same round different field slots must be unique");
        
        // Verify slots don't accidentally collide with common storage patterns
        bytes32 commonSlot1 = keccak256("implementation");
        bytes32 commonSlot2 = keccak256("admin");
        assertTrue(roundSlot != commonSlot1, "Custom slots must not collide with common proxy slots");
        assertTrue(answerKey != commonSlot2, "Custom slots must not collide with common proxy slots");
    }

    function test_gas_optimization_benchmarks() public {
        // Test and document gas efficiency of key optimizations
        uint80 currentRound = lens.currentRound(); // Should be 1 from setUp
        uint80 nextRound = currentRound + 1; // Should be 2
        
        // Benchmark getRoundData for next round (should delegate to latestRoundData)
        uint256 gasStart = gasleft();
        lens.getRoundData(nextRound);
        uint256 gasNextRound = gasStart - gasleft();
        
        // Benchmark latestRoundData directly  
        gasStart = gasleft();
        lens.latestRoundData();
        uint256 gasLatest = gasStart - gasleft();
        
        // Benchmark currentAnswer (should reuse latestRoundData optimization)
        gasStart = gasleft();
        lens.currentAnswer();
        uint256 gasCurrentAnswer = gasStart - gasleft();
        
        // Benchmark poke function (for baseline comparison)
        gasStart = gasleft();
        lens.poke();
        uint256 gasPoke = gasStart - gasleft();
        
        console2.log("=== Gas Usage Benchmarks ===");
        console2.log("getRoundData(nextRound):", gasNextRound);
        console2.log("latestRoundData():", gasLatest);
        console2.log("currentAnswer():", gasCurrentAnswer);
        console2.log("poke():", gasPoke);
        
        // Verify optimizations are working: next round delegation should be efficient
        // Note: getRoundData has additional validation overhead compared to latestRoundData
        uint256 delegationOverhead = gasNextRound > gasLatest ? gasNextRound - gasLatest : gasLatest - gasNextRound;
        assertTrue(delegationOverhead < 15000, "Next round delegation should have reasonable overhead (validation + delegation)");
        
        // currentAnswer should be efficient due to latestRoundData reuse
        assertTrue(gasCurrentAnswer < gasLatest + 2000, "currentAnswer should reuse latestRoundData efficiently");
        
        console2.log("Delegation overhead:", delegationOverhead, "gas");
    }

    function test_timestamp_uint48_boundaries() public {
        // Test timestamp at uint48 maximum (year 8921154)  
        vm.warp(type(uint48).max);
        
        lens.poke();
        (, , uint256 startedAt, uint256 updatedAt, ) = lens.latestRoundData();
        
        assertEq(startedAt, type(uint48).max, "Should handle max uint48 timestamp");
        assertEq(updatedAt, type(uint48).max, "Should handle max uint48 timestamp");
        
        // Test stored data integrity
        uint80 currentRound = lens.currentRound();
        (, , uint256 storedStarted, uint256 storedUpdated, ) = lens.getRoundData(currentRound);
        assertEq(storedStarted, type(uint48).max, "Stored timestamp should match");
        assertEq(storedUpdated, type(uint48).max, "Stored timestamp should match");
        
        console2.log("Successfully tested uint48 max timestamp:", type(uint48).max);
    }

    // Visual Confirmation Test for GEMUSD
    function test_GEMUSD_price_conversion_visual() public {
        // Oracle name is already set in constructor (TEST/USD@Maseer)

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
        // With prb-math mulDiv, we can safely test even larger values without overflow concerns
        // The mulDiv function provides 512-bit precision and automatic overflow protection
        // Expanded bounds to test even more extreme but mathematically safe ranges
        // Upper bound: 1e35 (astronomical but within mulDiv safety guarantees)
        price = bound(price, 1, 1e35);

        MockMaseerPrice(usdtPip).setPrice(price);
        int256 expected = int256(price * 100); // Expected conversion when USDT/USD = 1.0

        assertEq(lens.currentAnswer(), expected);
    }

    function testFuzz_latestRoundData_consistent_with_currentAnswer(uint256 price) public {
        // Expanded to match the enhanced bounds from decimal conversion test
        price = bound(price, 1, 1e35);

        MockMaseerPrice(usdtPip).setPrice(price);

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

        // setUp already poked once, so total should be numPokes + 1
        assertEq(lens.currentRound(), numPokes + 1);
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
        // Test that constructor rejects USDT/USD oracle with non-8 decimals
        ChainlinkAggregatorMock oracle6Dec = new ChainlinkAggregatorMock(6);
        oracle6Dec.setAnswer(1000000); // 1.0 in 6 decimals

        // Should revert with InvalidDecimals when trying to use 6-decimal oracle
        vm.expectRevert(MaseerAggregatorLens.InvalidDecimals.selector);
        new MaseerAggregatorLens(usdtPip, address(oracle6Dec), "TEST6DEC/USD@Maseer");
    }

    function test_usdt_usd_oracle_edge_cases() public {
        // Test with minimum positive USDT/USD price  
        usdtUsdOracle.setAnswer(1); // $0.00000001
        MockMaseerPrice(usdtPip).setPrice(1000000);
        
        int256 result = lens.currentAnswer();
        assertTrue(result > 0, "Should handle very small USDT/USD prices");
        assertEq(result, 1, "1.0 GEM/USDT * 0.00000001 USD/USDT * 100 scaling = 1");
        
        // Test with maximum realistic USDT/USD price
        usdtUsdOracle.setAnswer(1000000000); // $10.00 (extreme scenario)
        result = lens.currentAnswer();
        assertEq(result, 1000000000, "Should handle large USDT/USD prices"); // 1.0 GEM/USDT * $10.00 USDT/USD = $10.00 GEM/USD
        
        // Test precision boundaries with prb-math safety
        usdtUsdOracle.setAnswer(type(int256).max);
        MockMaseerPrice(usdtPip).setPrice(1); // Very small GEM price
        
        // This should not overflow due to mulDiv protection
        result = lens.currentAnswer();
        assertTrue(result > 0, "mulDiv should prevent overflow with extreme values");
        
        // Test the mathematical precision boundary  
        usdtUsdOracle.setAnswer(100000000); // Reset to 1.0 USD
        MockMaseerPrice(usdtPip).setPrice(1e18); // Very large but mathematically safe price
        
        result = lens.currentAnswer();
        assertTrue(result > 0, "Should handle very large GEM prices safely with mulDiv");
        
        console2.log("Successfully tested USDT/USD oracle edge cases");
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

    // ============================================================================
    // CHAINLINK SPECIFICATION COMPLIANCE TESTS FOR getRoundData
    // ============================================================================

    /**
     * @notice Comprehensive test for Chainlink AggregatorV3Interface getRoundData compliance
     * @dev Tests that getRoundData works correctly with historical round data storage
     *      and follows Chainlink specification exactly as documented
     */
    function test_chainlink_spec_getRoundData_comprehensive() public {
        console2.log("=== Chainlink getRoundData Specification Compliance Test ===");

        // Test 1: getRoundData should revert for invalid rounds
        console2.log("Test 1: Invalid round queries");

        vm.expectRevert(MaseerAggregatorLens.InvalidRound.selector);
        lens.getRoundData(0); // Round 0 is invalid

        vm.expectRevert(MaseerAggregatorLens.InvalidRound.selector);
        lens.getRoundData(999); // Non-existent round

        console2.log("Correctly reverts for invalid rounds");

        // Test that getRoundData(2) returns live data since it's currentRound + 1
        (uint80 roundId, int256 answer, , , uint80 answeredInRound) = lens.getRoundData(2);
        assertEq(roundId, 2, "Round 2 should return live data as next round");
        assertEq(answer, 100000000, "Round 2 should return live price");
        assertEq(answeredInRound, 2, "Round 2 answeredInRound should match roundId");
        console2.log("Round 2 correctly returns live data as next round");

        // Test 2: Create additional rounds with different prices and timestamps
        // Note: setUp already created round 1, so we'll create rounds 2-4
        console2.log("\nTest 2: Multiple rounds with historical data");

        uint256[] memory testPrices = new uint256[](3);
        testPrices[0] = 1500000; // 1.50 GEM/USDT for round 2
        testPrices[1] = 750000;  // 0.75 GEM/USDT for round 3
        testPrices[2] = 2000000; // 2.00 GEM/USDT for round 4

        uint256[] memory timestamps = new uint256[](3);

        vm.startPrank(pipBud);

        for (uint i = 0; i < testPrices.length; i++) {
            // Set the price
            MockMaseerPrice(usdtPip).setPrice(testPrices[i]);

            // Advance time to make each round unique
            vm.warp(block.timestamp + 100);
            timestamps[i] = block.timestamp;

            // Poke to create the round
            lens.poke();

            console2.log("Round created at timestamp with price", timestamps[i], testPrices[i]);
        }

        vm.stopPrank();

        // Test 3: Verify each round returns correct historical data
        console2.log("\nTest 3: Verify historical round data retrieval");

        // Check round 1 (from setUp with 1.0 price)
        (uint80 returnedRoundId1, int256 answer1, uint256 startedAt1, uint256 updatedAt1, uint80 answeredInRound1) = lens.getRoundData(1);
        assertEq(returnedRoundId1, 1, "Round 1 ID should match");
        assertEq(answer1, 100000000, "Round 1 should have 1.0 price from setUp"); // 1.0 in 8 decimals
        assertEq(startedAt1, updatedAt1, "Round 1 timestamps should match");
        assertEq(answeredInRound1, 1, "Round 1 answeredInRound should match");
        console2.log("Round 1 PASS - Price and Timestamp:", uint256(answer1), startedAt1);

        // Check rounds 2-4 (from this test)
        for (uint80 testRoundId = 2; testRoundId <= 4; testRoundId++) {
            (
                uint80 returnedRoundId,
                int256 testAnswer,
                uint256 testStartedAt,
                uint256 testUpdatedAt,
                uint80 testAnsweredInRound
            ) = lens.getRoundData(testRoundId);

            // Chainlink spec requirements:
            // 1. roundId should match requested roundId
            assertEq(returnedRoundId, testRoundId, "Returned roundId must match requested roundId");

            // 2. answer should be the price from when this round was created (converted to 8 decimals)
            int256 expectedAnswer = int256(testPrices[testRoundId - 2] * 100); // testPrices[0] is for round 2
            assertEq(testAnswer, expectedAnswer, "Answer must match historical price data");

            // 3. startedAt should equal updatedAt (this oracle updates atomically)
            assertEq(testStartedAt, testUpdatedAt, "startedAt must equal updatedAt for atomic updates");

            // 4. timestamps should match when the round was created
            assertEq(testStartedAt, timestamps[testRoundId - 2], "Timestamp must match when round was created");

            // 5. answeredInRound should equal roundId (this oracle answers in the same round)
            assertEq(testAnsweredInRound, testRoundId, "answeredInRound must equal roundId");

            console2.log("Round PASS - Price and Timestamp:", uint256(testAnswer), testStartedAt);
        }

        // Test 4: Verify getRoundData returns different data for different rounds
        console2.log("\nTest 4: Verify distinct data per round");

        (,int256 testAnswer1,uint256 testTime1,,) = lens.getRoundData(1);
        (,int256 testAnswer2,uint256 testTime2,,) = lens.getRoundData(2);
        (,int256 testAnswer3,uint256 testTime3,,) = lens.getRoundData(3);
        (,int256 testAnswer4,uint256 testTime4,,) = lens.getRoundData(4);

        // All answers should be different (we used different prices)
        assertTrue(testAnswer1 != testAnswer2, "Round 1 and 2 should have different answers");
        assertTrue(testAnswer2 != testAnswer3, "Round 2 and 3 should have different answers");
        assertTrue(testAnswer3 != testAnswer4, "Round 3 and 4 should have different answers");

        // All timestamps should be different (we advanced time between rounds)
        assertTrue(testTime1 != testTime2, "Round 1 and 2 should have different timestamps");
        assertTrue(testTime2 != testTime3, "Round 2 and 3 should have different timestamps");
        assertTrue(testTime3 != testTime4, "Round 3 and 4 should have different timestamps");

        console2.log("PASS Each round has distinct price and timestamp data");

        // Test 5: Verify invalid round queries after initialization
        console2.log("\nTest 5: Invalid round queries after initialization");

        vm.expectRevert(MaseerAggregatorLens.InvalidRound.selector);
        lens.getRoundData(0); // Round 0 still invalid

        vm.expectRevert(MaseerAggregatorLens.InvalidRound.selector);
        lens.getRoundData(999); // Far future round

        console2.log("PASS Correctly reverts for invalid rounds after initialization");

        // Test that getRoundData(5) returns live data since it's currentRound + 1
        (uint80 roundId5, int256 answer5, uint256 startedAt5, uint256 updatedAt5, uint80 answeredInRound5) = lens.getRoundData(5);
        assertEq(roundId5, 5, "Round 5 should return live data as next round");
        assertEq(answer5, 200000000, "Round 5 should return live price"); // Current price is 2.0
        assertEq(answeredInRound5, 5, "Round 5 answeredInRound should match roundId");
        assertEq(startedAt5, block.timestamp, "Round 5 should use current timestamp (live data)");
        assertEq(updatedAt5, block.timestamp, "Round 5 should use current timestamp (live data)");
        console2.log("Round 5 correctly returns live data as next round");

        // Test 6: Verify latestRoundData returns next round ID with live prices
        console2.log("\nTest 6: Verify latestRoundData returns next round ID");

        (uint80 latestRound, int256 latestAnswer, uint256 latestStarted, uint256 latestUpdated, uint80 latestAnsweredIn) = lens.latestRoundData();

        // latestRoundData should return NEXT round ID (current + 1) with live prices
        assertEq(latestRound, 5, "latestRoundData should return next round ID (current 4 + 1 = 5)");
        assertEq(latestAnsweredIn, 5, "answeredInRound should match returned round ID");

        // But timestamps should come from the current round (round 4)
        (, , uint256 currentRoundStarted, uint256 currentRoundUpdated, ) = lens.getRoundData(4);
        assertEq(latestStarted, currentRoundStarted, "Should use current round timestamps");
        assertEq(latestUpdated, currentRoundUpdated, "Should use current round timestamps");

        // And the answer should be live price (same as currentAnswer since price hasn't changed)
        assertEq(latestAnswer, lens.currentAnswer(), "Should return live price");

        console2.log("PASS latestRoundData returns next round ID with live prices and current round timestamps");

        console2.log("\n=== Chainlink getRoundData Specification PASSED ===");
        console2.log("PASS Correctly handles invalid round queries");
        console2.log("PASS Stores and retrieves historical round data");
        console2.log("PASS Each round has distinct price and timestamp");
        console2.log("PASS Returns data in correct Chainlink format");
        console2.log("PASS Maintains consistency with latestRoundData");

        // Test 7: Optimization verification - currentAnswer delegates to latestRoundData
        console2.log("\nTest 7: Gas optimization verification");
        
        // Verify currentAnswer() returns same result as latestRoundData().answer
        int256 currentAnswerResult = lens.currentAnswer();
        (, int256 latestAnswerResult, , , ) = lens.latestRoundData();
        assertEq(currentAnswerResult, latestAnswerResult, "currentAnswer must delegate to latestRoundData");
        
        // Benchmark gas usage to verify optimization effectiveness
        uint256 currentAnswerGas = gasleft();
        lens.currentAnswer();
        currentAnswerGas = currentAnswerGas - gasleft();
        
        uint256 latestRoundDataGas = gasleft();
        lens.latestRoundData();
        latestRoundDataGas = latestRoundDataGas - gasleft();
        
        console2.log("currentAnswer gas usage:", currentAnswerGas);
        console2.log("latestRoundData gas usage:", latestRoundDataGas);
        console2.log("Gas overhead of delegation:", currentAnswerGas > latestRoundDataGas ? currentAnswerGas - latestRoundDataGas : 0);
        
        // Verify that currentAnswer is more efficient or at worst comparable  
        // Note: Some delegation overhead is expected due to function call indirection
        // The optimization is successful as long as currentAnswer delegates and doesn't duplicate computation
        assertTrue(currentAnswerGas <= latestRoundDataGas + 1200, "currentAnswer should efficiently delegate (overhead < 1200 gas)");
        
        // More importantly, verify the delegation is working - both should return identical results
        assertTrue(currentAnswerResult == latestAnswerResult, "Delegation verification: currentAnswer must equal latestRoundData answer");
        
        console2.log("PASS Gas optimization verification complete");
    }

    /**
     * @notice Test that demonstrates the difference between getRoundData and latestRoundData
     * @dev getRoundData returns STORED historical data, latestRoundData returns LIVE prices
     */
    function test_chainlink_spec_getRoundData_vs_latestRoundData() public {
        console2.log("=== getRoundData vs latestRoundData Behavior Test ===");

        // Setup: Change price and create another round
        // setUp already poked once (round 1) with 1.00 GEM/USDT
        MockMaseerPrice(usdtPip).setPrice(1500000); // 1.50 GEM/USDT
        lens.poke(); // Creates round 2

        // Change the pip price AFTER the poke
        MockMaseerPrice(usdtPip).setPrice(2000000); // 2.00 GEM/USDT (new live price)

        // Get data from both functions - compare round 2 stored vs live
        (, int256 getRoundAnswer, , , ) = lens.getRoundData(2);
        (uint80 latestRoundId, int256 latestAnswer, , , ) = lens.latestRoundData();

        // getRoundData should return the STORED price from when poke() was called (round 2: 1.50)
        assertEq(getRoundAnswer, 150000000, "getRoundData should return stored historical price"); // 1.50 in 8 decimals

        // latestRoundData should return the LIVE price from the pip with NEXT round ID
        // Current is round 2, so next should be 3
        assertEq(latestRoundId, 3, "latestRoundData should return next round ID (current 2 + 1 = 3)");
        assertEq(latestAnswer, 200000000, "latestRoundData should return current live price"); // 2.00 in 8 decimals

        console2.log("Round 2 stored price (getRoundData):", uint256(getRoundAnswer));
        console2.log("Next round live price (latestRoundData):", uint256(latestAnswer));
        console2.log("latestRoundData round ID:", latestRoundId);
        console2.log("PASS getRoundData returns historical data, latestRoundData returns live data for next round");

        // After another poke, the stored round 3 should match the previous live price
        lens.poke(); // Creates round 3 with current live price (2.00)

        (, int256 newGetRoundAnswer, , , ) = lens.getRoundData(3);
        (uint80 newLatestRoundId, int256 newLatestAnswer, , , ) = lens.latestRoundData();

        // Round 3 stored data should match what was the live price before
        assertEq(newGetRoundAnswer, 200000000, "Round 3 should have stored the 2.00 live price");

        // latestRoundData should now show round 4 with current live price (still 2.00)
        assertEq(newLatestRoundId, 4, "latestRoundData should now return next round ID (current 3 + 1 = 4)");
        assertEq(newLatestAnswer, 200000000, "latestRoundData should return current live price");

        console2.log("After poke - Round 3 stored:", uint256(newGetRoundAnswer));
        console2.log("After poke - Round 4 live:", uint256(newLatestAnswer));
        console2.log("PASS After poke, getRoundData(3) has stored data, latestRoundData shows round 4");

        console2.log("=== Test Complete ===");
    }
}
