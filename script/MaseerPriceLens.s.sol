// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.13;

import {Script, console} from "forge-std/Script.sol";
import {MaseerPriceLens} from "../src/MaseerPriceLens.sol";
import {MaseerProxy} from "maseer-one/MaseerProxy.sol";

contract MaseerPriceLensScript is Script {

    function setUp() public {}

    function run() public {
        vm.startBroadcast();

        vm.stopBroadcast();
    }
}
