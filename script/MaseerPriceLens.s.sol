// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.13;

import {Script, console} from "forge-std/Script.sol";
import {MaseerPriceLens} from "../src/MaseerPriceLens.sol";
import {MaseerProxy} from "maseer-one/MaseerProxy.sol";

contract MaseerPriceLensScript is Script {

    address public constant AUTH = 0xb56F413dbCe352cfd71f221029CFC84580133F66;

    address public pip;
    address public DEPLOYER;
    Stable[8] public stables;
    address[8] public lens_addresses;

    struct Stable {
        uint8 decimals;
        string name;
    }

    function setUp(address pip_) public {
        pip = pip_;
        stables[0] = Stable({decimals: 6, name: "USDT/USDC"});
        stables[1] = Stable({decimals: 18, name: "USDT/USDS"});
        stables[2] = Stable({decimals: 18, name: "USDT/USDe"});
        stables[3] = Stable({decimals: 18, name: "USDT/DAI"});
        stables[4] = Stable({decimals: 18, name: "USDT/USD1"});
        stables[5] = Stable({decimals: 18, name: "USDT/USDtb"});
        stables[6] = Stable({decimals: 18, name: "USDT/FDUSD"});
        stables[7] = Stable({decimals: 6, name: "USDT/PYUSD"});
    }

    function run(uint256 index) public {
        vm.startBroadcast();

        DEPLOYER = tx.origin;
        console.log("Deployer address: ", DEPLOYER);

        _deploy_lens(index);

        vm.stopBroadcast();
    }

    function run_all() public {
        vm.startBroadcast();

        DEPLOYER = tx.origin;
        console.log("Deployer address: ", DEPLOYER);

        for (uint256 i = 0; i < stables.length; i++) {
            _deploy_lens(i);
        }

        vm.stopBroadcast();
    } 

    function _deploy_lens(uint256 index) internal {
        Stable memory stable = stables[index];
        console.log("========= Deploying stable", stable.name, "=========");
        console.log();
        console.log("Pip:       ", pip);
        console.log("Decimals:  ", stable.decimals);
        console.log("Name:      ", stable.name);
        console.log();

        address impl = address(new MaseerPriceLens(pip, stable.decimals));
        console.log("Lens Impl  ", address(impl));
        address lens = address(new MaseerProxy(impl));
        console.log("Lens Proxy ", address(lens));
        MaseerPriceLens(lens).file("name", _stringToBytes32(stable.name));

        // Set up Proxy auth to AUTH
        MaseerProxy(lens).relyProxy(AUTH);
        // DEPLOYER should not have access to the proxy
        MaseerProxy(lens).denyProxy(DEPLOYER);
        // This implementation does not use traditional auth so we need to deny the deployer
        // Future implementations that need traditional needs to include a permissioned 
        // initialize to setup auth locally
        MaseerPriceLens(lens).deny(DEPLOYER);

        lens_addresses[index] = lens;

        console.log();
        console.log("********* Deployed stable", stable.name, "*********");
        console.log();
    }

    function _stringToBytes32(string memory s) internal pure returns (bytes32) {
        return bytes32(bytes(s));
    }
}
