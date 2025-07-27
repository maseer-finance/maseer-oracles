// SPDX-License-Identifier: BUSL-1.1
pragma solidity ^0.8.28;

import {Test, console2} from "forge-std/Test.sol";
import {MaseerAggregatorLens, AggregatorV3Interface} from "../src/MaseerAggregatorLens.sol";
import {MockMaseerPrice} from "./mocks/MockMaseerPrice.sol";

contract LiveChainlinkIntegrationTest is Test {
    
    // Live Chainlink USDT/USD oracle address on mainnet
    address constant USDT_USD_ORACLE = 0x3E7d1eAB13ad0104d2750B8863b489D65364e32D;
    
    MaseerAggregatorLens public lens;
    MockMaseerPrice public pip;
    bool public hasFork = false;
    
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
                
                // Deploy lens with live USDT/USD oracle
                lens = new MaseerAggregatorLens(address(pip), USDT_USD_ORACLE);
                
                console2.log("Deployed MaseerAggregatorLens with live USDT/USD oracle");
                console2.log("USDT/USD Oracle:", USDT_USD_ORACLE);
            }
        } catch {
            console2.log("ETH_RPC_URL not set - skipping live Chainlink tests");
            hasFork = false;
        }
    }
    
    function test_live_usdt_usd_oracle_integration() public {
        if (!hasFork) {
            console2.log("Skipping test - no mainnet fork available");
            return;
        }
        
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
    
    function test_live_oracle_properties() public {
        if (!hasFork) {
            console2.log("Skipping test - no mainnet fork available");
            return;
        }
        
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
    
    function test_live_oracle_error_handling() public {
        if (!hasFork) {
            console2.log("Skipping test - no mainnet fork available");
            return;
        }
        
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
        
        console2.log("Live oracle error handling verified");
    }
}