// SPDX-License-Identifier: BUSL-1.1
pragma solidity ^0.8.28;

import {Test, console2} from "forge-std/Test.sol";

import {MaseerAggregatorLens, MaseerImplementation} from "../src/MaseerAggregatorLens.sol";
import {MockMaseerPrice} from "./mocks/MockMaseerPrice.sol";
import {MaseerProxy} from "maseer-one/MaseerProxy.sol";

contract MaseerAggregatorLensTest is Test {

    address             alice;
    address             bob;
    address             pipAuth;
    address             pipBud;
    address             usdtPip;
    address             pipImpl;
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

        pipImpl = address(new MaseerAggregatorLens(usdtPip));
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
        MockMaseerPrice(usdtPip).setDecimals(18);
        vm.expectRevert("MaseerAggregatorLens: pip must have 6 decimals");
        new MaseerAggregatorLens(usdtPip);
    }

    // currentAnswer Tests
    function test_currentAnswer_returns_scaled_price() public view {
        // 1.0 in 6 decimals (1000000) should become 100000000 in 8 decimals
        assertEq(lens.currentAnswer(), 100000000);
    }

    function test_currentAnswer_scales_different_values() public {
        MockMaseerPrice(usdtPip).setPrice(1500000); // 1.5 in 6 decimals
        assertEq(lens.currentAnswer(), 150000000); // 1.5 in 8 decimals

        MockMaseerPrice(usdtPip).setPrice(500000); // 0.5 in 6 decimals
        assertEq(lens.currentAnswer(), 50000000); // 0.5 in 8 decimals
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
        vm.expectRevert("MaseerAggregatorLens: invalid round");
        lens.getRoundData(0);

        vm.expectRevert("MaseerAggregatorLens: invalid round");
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

    // Visual Confirmation Test for CANAUSD
    function test_CANAUSD_price_conversion_visual() public {
        // Set oracle name to CANAUSD
        vm.prank(pipAuth);
        lens.file("name", bytes32("CANAUSD"));

        // Test various CANA/USDT prices in 6 decimals (pip uses 6 decimals to match USDT)
        // We assume 1 USDT == 1 USD for our aggregator
        uint256[] memory testPrices = new uint256[](5);
        testPrices[0] = 750000;   // 0.75 CANA per USDT
        testPrices[1] = 1000000;  // 1.00 CANA per USDT (parity)
        testPrices[2] = 1350000;  // 1.35 CANA per USDT
        testPrices[3] = 1250000;  // 1.25 CANA per USDT
        testPrices[4] = 500000;   // 0.50 CANA per USDT

        console2.log("=== CANAUSD Oracle Price Conversion Test ===");
        console2.log("Oracle Name:", lens.description());
        console2.log("Source: CANA/USDT pip (6 decimals) -> CANA/USD aggregator (8 decimals)");
        console2.log("");

        for (uint i = 0; i < testPrices.length; i++) {
            MockMaseerPrice(usdtPip).setPrice(testPrices[i]);

            // Get pip data
            uint256 pipPrice = MockMaseerPrice(usdtPip).read();

            // Get aggregator data
            int256 aggregatorPrice = lens.currentAnswer();

            console2.log("--- Test Case", i + 1, "---");
            console2.log("Pip Price (6 decimals):", pipPrice);
            console2.log("Pip = CANA", pipPrice, "/ 1000000");
            console2.log("Aggregator Price (8 decimals):", uint256(aggregatorPrice));
            console2.log("Aggregator = CANA", uint256(aggregatorPrice), "/ 100000000");
            console2.log("Conversion Factor: x100 (6->8 decimals)");
            console2.log("Validation: pip * 100 =", pipPrice * 100);
            console2.log("Validation: aggregator =", uint256(aggregatorPrice));
            console2.log("");

            // Verify conversion is correct
            assertEq(uint256(aggregatorPrice), pipPrice * 100);
        }

        console2.log("=== All CANAUSD conversions verified ===");
    }

    // Fuzz Tests
    function testFuzz_currentAnswer_decimal_conversion(uint256 price) public {
        price = bound(price, 1, type(uint256).max / 100); // Avoid overflow

        MockMaseerPrice(usdtPip).setPrice(price);
        int256 expected = int256(price * 100); // 6 to 8 decimals conversion

        assertEq(lens.currentAnswer(), expected);
    }

    function testFuzz_latestRoundData_consistent_with_currentAnswer(uint256 price) public {
        price = bound(price, 1, type(uint256).max / 100);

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
        // Test precision at different price ranges
        price = bound(price, 1, 1e12); // Up to 1M tokens in 6 decimals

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
        // Test with large but realistic prices for 6-decimal feeds
        // Upper bound ensures price * 100 doesn't overflow int256
        price = bound(price, 1e12, uint256(type(int256).max) / 100); // 1M to safe int256 range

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
}
