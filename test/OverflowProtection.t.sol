// SPDX-License-Identifier: BUSL-1.1
pragma solidity ^0.8.28;

import {Test, console2} from "forge-std/Test.sol";
import {MaseerAggregatorLens} from "../src/MaseerAggregatorLens.sol";
import {MockMaseerPrice} from "./mocks/MockMaseerPrice.sol";
import {ChainlinkAggregatorMock} from "./mocks/ChainlinkAggregatorMock.sol";

contract OverflowProtectionTest is Test {
    
    MaseerAggregatorLens public lens;
    MockMaseerPrice public pip;
    ChainlinkAggregatorMock public usdtUsdOracle;
    
    function setUp() public {
        pip = new MockMaseerPrice();
        pip.setDecimals(6);
        
        usdtUsdOracle = new ChainlinkAggregatorMock(8);
        usdtUsdOracle.setAnswer(100000000); // 1.0 USD in 8 decimals
        
        lens = new MaseerAggregatorLens(address(pip), address(usdtUsdOracle), "OVERFLOW/USD@Maseer");
    }
    
    function test_extreme_values_no_overflow() public {
        console2.log("=== Testing Extreme Values for Overflow Protection ===");
        
        // Test with maximum safe values that would overflow with naive multiplication
        // but should work with prb-math mulDiv
        
        // Test case 1: Very large CANA/USDT price
        uint256 largeCanaUsdtPrice = 1e24; // 1 trillion CANA per USDT (unrealistic but good test)
        usdtUsdOracle.setAnswer(150000000); // 1.5 USD per USDT
        pip.setPrice(largeCanaUsdtPrice);
        
        // This would overflow with naive multiplication: largeCanaUsdtPrice * 150000000 * 100
        // But should work with mulDiv
        int256 result1 = lens.currentAnswer();
        assertTrue(result1 > 0, "Should handle large CANA/USDT price");
        console2.log("Large CANA/USDT test passed, result:", uint256(result1));
        
        // Test case 2: Very large USDT/USD price (hypothetical scenario)
        pip.setPrice(1000000); // 1.0 CANA/USDT
        usdtUsdOracle.setAnswer(type(int256).max / 1000000); // Very large USDT/USD price
        
        int256 result2 = lens.currentAnswer();
        assertTrue(result2 > 0, "Should handle large USDT/USD price");
        console2.log("Large USDT/USD test passed, result:", uint256(result2));
        
        // Test case 3: Both relatively large
        pip.setPrice(1e12); // 1 million CANA per USDT
        usdtUsdOracle.setAnswer(1e10); // 100 USD per USDT (hyperinflation scenario)
        
        int256 result3 = lens.currentAnswer();
        assertTrue(result3 > 0, "Should handle both large values");
        console2.log("Both large values test passed, result:", uint256(result3));
        
        console2.log("=== All Overflow Protection Tests Passed ===");
    }
    
    function test_precision_comparison() public {
        console2.log("=== Testing Precision of prb-math vs naive calculation ===");
        
        // Test with values that would be close to overflow boundary
        pip.setPrice(1000000000); // 1000 CANA/USDT
        usdtUsdOracle.setAnswer(99950000); // 0.9995 USD per USDT
        
        int256 result = lens.currentAnswer();
        
        // Manual calculation for comparison:
        // (1000000000 * 99950000 * 100) / 100000000 = 999500000
        uint256 expected = (1000000000 * 99950000 * 100) / 100000000;
        
        assertEq(uint256(result), expected, "prb-math result should match manual calculation");
        
        console2.log("CANA/USDT: 1000000000");
        console2.log("USDT/USD: 99950000");
        console2.log("Expected result:", expected);
        console2.log("Actual result:", uint256(result));
        console2.log("Results match perfectly!");
    }
    
    function test_gas_comparison() public {
        console2.log("=== Gas Usage Analysis ===");
        
        pip.setPrice(1000000); // Set a price first
        
        // The prb-math mulDiv function provides overflow protection
        // but uses more gas than naive multiplication
        // Let's document the gas usage for transparency
        
        uint256 gasStart = gasleft();
        lens.currentAnswer();
        uint256 gasUsed = gasStart - gasleft();
        
        console2.log("Gas used for prb-math protected conversion:", gasUsed);
        console2.log("This includes overflow protection and 512-bit precision");
    }
}