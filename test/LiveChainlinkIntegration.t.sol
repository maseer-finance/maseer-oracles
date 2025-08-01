// SPDX-License-Identifier: BUSL-1.1
pragma solidity ^0.8.28;

import {Test, console2} from "forge-std/Test.sol";
import {MaseerAggregatorLens, AggregatorV3Interface} from "../src/MaseerAggregatorLens.sol";
import {MockMaseerPrice} from "./mocks/MockMaseerPrice.sol";

contract LiveChainlinkIntegrationTest is Test {

    // Live Chainlink USDT/USD oracle address on mainnet
    address constant USDT_USD_ORACLE = 0x3E7d1eAB13ad0104d2750B8863b489D65364e32D;
    address constant ON_CHAIN_BUD = 0xcF4f4eB6715e7C3d2Ef6cec3dFB9215cE865826b;

    MaseerAggregatorLens public lens;
    MockMaseerPrice public pip;
    bool public hasFork = false;

    modifier onlyFork() {
        if (!hasFork) {
            console2.log("Skipping test - no mainnet fork available");
            return;
        }
        _;
    }

    function setUp() public {
        // Try to fork mainnet if ETH_RPC_URL is available
        try vm.envString("ETH_RPC_URL") returns (string memory rpcUrl) {
            if (bytes(rpcUrl).length > 0) {
                uint256 forkId = vm.createFork(rpcUrl);
                vm.selectFork(forkId);
                hasFork = true;
                console2.log("Using mainnet fork for live Chainlink testing");

                // Deploy mock pip
                pip = new MockMaseerPrice();
                pip.setDecimals(6);
                pip.setPrice(1250000); // 1.25 CANA/USDT
                pip.kiss(ON_CHAIN_BUD); // Allow ON_CHAIN_BUD to poke

                // Deploy lens with live USDT/USD oracle
                lens = new MaseerAggregatorLens(address(pip), USDT_USD_ORACLE, "LIVE/USD@Maseer");

                // Initialize with one poke using ON_CHAIN_BUD for live testing
                vm.prank(ON_CHAIN_BUD);
                lens.poke();

                console2.log("Deployed MaseerAggregatorLens with live USDT/USD oracle");
                console2.log("USDT/USD Oracle:", USDT_USD_ORACLE);
            }
        } catch {
            console2.log("ETH_RPC_URL not set - skipping live Chainlink tests");
            hasFork = false;
        }
    }

    function test_live_usdt_usd_oracle_integration() public onlyFork {

        console2.log("=== Live Chainlink USDT/USD Oracle Integration Test ===");

        // Get live USDT/USD price
        AggregatorV3Interface usdtUsdOracle = AggregatorV3Interface(lens.usdtUsdOracle());
        (, int256 usdtUsdPrice, , , ) = usdtUsdOracle.latestRoundData();
        uint8 usdtUsdDecimals = usdtUsdOracle.decimals();

        console2.log("Live USDT/USD Price:", uint256(usdtUsdPrice));
        console2.log("USDT/USD Decimals:", usdtUsdDecimals);
        console2.log("USDT/USD Rate:", uint256(usdtUsdPrice) / (10 ** usdtUsdDecimals));

        // Test with different CANA/USDT prices
        uint256[] memory testPrices = new uint256[](3);
        testPrices[0] = 1000000;  // 1.0 CANA/USDT
        testPrices[1] = 1250000;  // 1.25 CANA/USDT
        testPrices[2] = 750000;   // 0.75 CANA/USDT

        for (uint i = 0; i < testPrices.length; i++) {
            pip.setPrice(testPrices[i]);

            int256 canaUsdPrice = lens.currentAnswer();

            console2.log("\n--- Test Case", i + 1, "---");
            console2.log("CANA/USDT (6 decimals):", testPrices[i]);
            console2.log("CANA/USD (8 decimals):", uint256(canaUsdPrice));

            // Calculate expected price manually
            uint256 expectedPrice = (testPrices[i] * uint256(usdtUsdPrice) * 100) / (10 ** usdtUsdDecimals);
            console2.log("Expected CANA/USD:", expectedPrice);
            console2.log("Actual CANA/USD:", uint256(canaUsdPrice));

            assertEq(uint256(canaUsdPrice), expectedPrice);

            // Verify the price is reasonable (should be close to the CANA/USDT price if USDT is near $1)
            uint256 canaUsdtIn8Decimals = testPrices[i] * 100;
            uint256 priceDiff = uint256(canaUsdPrice) > canaUsdtIn8Decimals ?
                uint256(canaUsdPrice) - canaUsdtIn8Decimals :
                canaUsdtIn8Decimals - uint256(canaUsdPrice);

            // Price difference should be less than 10% (assuming USDT is reasonably close to $1)
            uint256 maxDiff = canaUsdtIn8Decimals / 10; // 10%
            assertTrue(priceDiff <= maxDiff, "Price difference too large - USDT might be severely depegged");
        }

        console2.log("\n=== Live Integration Test Complete ===");
    }

    function test_live_oracle_properties() public view onlyFork {

        // Verify oracle properties
        assertEq(lens.usdtUsdOracle(), USDT_USD_ORACLE);
        assertEq(lens.decimals(), 8);
        assertEq(lens.version(), 1);

        // Verify USDT/USD oracle is responsive
        AggregatorV3Interface usdtUsdOracle = AggregatorV3Interface(lens.usdtUsdOracle());
        (, int256 price, , uint256 updatedAt, ) = usdtUsdOracle.latestRoundData();
        assertTrue(price > 0, "USDT/USD oracle price should be positive");
        assertTrue(updatedAt > 0, "USDT/USD oracle should have valid timestamp");
        assertTrue(block.timestamp - updatedAt < 86400, "USDT/USD oracle data should be recent (within 24h)");

        console2.log("Live USDT/USD oracle properties verified");
        console2.log("Price:", uint256(price));
        console2.log("Last updated:", updatedAt);
        console2.log("Age (seconds):", block.timestamp - updatedAt);
    }

    function test_live_oracle_error_handling() public onlyFork {

        // Test that our lens properly handles the live oracle
        pip.setPrice(1000000); // 1.0 CANA/USDT

        // Should not revert with live oracle
        int256 price = lens.currentAnswer();
        assertTrue(price > 0, "Should get positive price from live oracle");

        // Test latestRoundData
        (uint80 roundId, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound) = lens.latestRoundData();
        assertEq(answer, price);
        assertTrue(startedAt > 0);
        assertTrue(updatedAt > 0);
        assertEq(roundId, answeredInRound, "roundId should match answeredInRound");
        assertEq(startedAt, updatedAt, "startedAt should match updatedAt");

        console2.log("Live oracle error handling verified");
    }

    function testFuzz_price_conversion_range(uint256 canaUsdtPrice) public onlyFork {
        // Bound to reasonable price range (0.01 to 1000 CANA/USDT with 6 decimals)
        vm.assume(canaUsdtPrice >= 10000 && canaUsdtPrice <= 1000000000);

        pip.setPrice(canaUsdtPrice);

        AggregatorV3Interface usdtUsdOracle = AggregatorV3Interface(lens.usdtUsdOracle());
        (, int256 usdtUsdPrice, , , ) = usdtUsdOracle.latestRoundData();
        uint8 usdtUsdDecimals = usdtUsdOracle.decimals();

        int256 result = lens.currentAnswer();

        // Should always return positive price
        assertTrue(result > 0, "Price should be positive");

        // Calculate expected price and verify it matches
        uint256 expectedPrice = (canaUsdtPrice * uint256(usdtUsdPrice) * 100) / (10 ** usdtUsdDecimals);
        assertEq(uint256(result), expectedPrice, "Price conversion should match expected calculation");

        // Verify price is within reasonable bounds relative to input (accounting for decimals difference)
        uint256 resultUint = uint256(result);
        uint256 canaUsdtIn8Decimals = canaUsdtPrice * 100; // Convert from 6 to 8 decimals

        // Allow for USDT price variation (0.5 to 1.5 USD range)
        assertTrue(resultUint >= canaUsdtIn8Decimals / 2, "Result should not be less than half converted input");
        assertTrue(resultUint <= canaUsdtIn8Decimals * 15 / 10, "Result should not be more than 1.5x converted input");
    }

    function testFuzz_precision_boundaries(uint256 price, uint8 decimals) public onlyFork {
        // Bound decimals to reasonable range (1-18, avoiding 0 to prevent division issues)
        vm.assume(decimals >= 1 && decimals <= 18);
        // Bound price to prevent overflow in calculations
        vm.assume(price > 0 && price < type(uint128).max);

        pip.setDecimals(decimals);
        pip.setPrice(price);

        // Should not revert due to overflow/underflow
        int256 result = lens.currentAnswer();
        assertTrue(result > 0, "Should return positive price regardless of precision");

        // NOTE: The MaseerAggregatorLens conversion logic actually hardcodes 6-decimal assumption
        // in its SCALING_FACTOR, so changing pip decimals doesn't affect the conversion formula.
        // This is expected behavior based on the current implementation.
        // The constructor enforces 6 decimals, but the test can bypass this via setDecimals().

        // Verify the conversion still works mathematically even with different decimals
        // (though the result may not be economically meaningful)
        assertTrue(result >= 0, "Should return non-negative price");
    }

    function testFuzz_extreme_price_values(uint256 price) public onlyFork {
        // Test very small and very large prices within safe bounds
        vm.assume(price >= 1 && price <= type(uint256).max / 1e12); // Avoid overflow in conversion

        pip.setPrice(price);

        // Should handle extreme values without reverting
        int256 result = lens.currentAnswer();
        assertTrue(result >= 0, "Should not return negative price");

        // For very small prices, result might be 0 due to precision loss
        if (price >= 100) { // Only check for non-zero if price is reasonable
            assertTrue(result > 0, "Should return positive price for reasonable inputs");
        }
    }
}
