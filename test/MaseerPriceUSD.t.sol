// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.13;

import {Test, console} from "forge-std/Test.sol";
import {MaseerPriceUSD} from "../src/MaseerPriceUSD.sol";

contract MaseerPriceUSDTest is Test {
    MaseerPriceUSD public maseerPriceUSD;

    function setUp() public {
        maseerPriceUSD = new MaseerPriceUSD();
    }

    function test_MaseerPriceUSD() public {
        assertEq(maseerPriceUSD.name(), "MaseerPriceUSD");
        assertEq(maseerPriceUSD.decimals(), 18);
        assertEq(maseerPriceUSD.paused(), true);
    }

    
}
