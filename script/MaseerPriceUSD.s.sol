// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.13;

import {Script, console} from "forge-std/Script.sol";
import {MaseerPriceUSD} from "../src/MaseerPriceUSD.sol";
contract MaseerPriceUSDScript is Script {

    function setUp() public {}

    function run() public {
        vm.startBroadcast();

        vm.stopBroadcast();
    }
}
