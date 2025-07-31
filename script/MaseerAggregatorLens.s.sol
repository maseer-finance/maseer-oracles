// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.13;

import {Script, console} from "forge-std/Script.sol";
import {MaseerAggregatorLens} from "../src/MaseerAggregatorLens.sol";
import {MaseerProxy} from "maseer-one/MaseerProxy.sol";

contract MaseerAggregatorLensScript is Script {

    // Mainnet
    address public constant AUTH      = 0xb56F413dbCe352cfd71f221029CFC84580133F66;
    address public constant CLUSDTUSD = 0x3E7d1eAB13ad0104d2750B8863b489D65364e32D;
    address public constant PIP       = 0xE7c5c484A61Cc93A638F67906a9900d94b40FDA7;

    address public pip;
    address public DEPLOYER;
    address public lensAddress;

    function run() public {
        pip = PIP;
        vm.startBroadcast();

        DEPLOYER = tx.origin;
        console.log("Deployer address: ", DEPLOYER);

        _deployLens();

        vm.stopBroadcast();
    }

    function _deployLens() internal {
        console.log("========= Deploying MaseerAggregatorLens =========");
        console.log();
        console.log("Pip:             ", pip);
        console.log("USDT/USD Oracle: ", CLUSDTUSD);
        console.log("Target:          CANAUSD (6 -> 8 decimals)");
        console.log();

        // Deploy implementation with name
        address impl = address(new MaseerAggregatorLens(pip, CLUSDTUSD, "CANA/USD@Maseer"));
        console.log("Lens Impl  ", address(impl));

        // Deploy proxy
        address lens = address(new MaseerProxy(impl));
        console.log("Lens Proxy ", address(lens));

        // Oracle name is set immutably in constructor

        // Set up lens auth to AUTH
        MaseerAggregatorLens(lens).rely(AUTH);
        require(MaseerAggregatorLens(lens).wards(AUTH) == 1, "AUTH must have lens wards");

        // Set up Proxy auth to AUTH
        MaseerProxy(lens).relyProxy(AUTH);
        require(MaseerProxy(lens).wardsProxy(AUTH) == 1, "AUTH must have proxy wards");

        // DEPLOYER should not have access to the proxy
        MaseerProxy(lens).denyProxy(DEPLOYER);
        require(MaseerProxy(lens).wardsProxy(DEPLOYER) == 0, "DEPLOYER must not have proxy wards");

        // This implementation does not use traditional auth so we need to deny the deployer
        MaseerAggregatorLens(lens).deny(DEPLOYER);
        require(MaseerAggregatorLens(lens).wards(DEPLOYER) == 0, "DEPLOYER must not have lens wards");

        lensAddress = lens;

        console.log();
        console.log("********* Deployed MaseerAggregatorLens *********");
        console.log("Proxy Address:  ", lens);
        console.log("Implementation: ", impl);
        console.log("Oracle Name:    ", MaseerAggregatorLens(lens).description());
        console.log("Decimals:       ", MaseerAggregatorLens(lens).decimals());
        console.log("Version:        ", MaseerAggregatorLens(lens).version());
        console.log("Pip Address:    ", MaseerAggregatorLens(lens).pip());
        console.log("USDT/USD Oracle:", MaseerAggregatorLens(lens).usdtUsdOracle());
        console.log("Paused:         ", MaseerAggregatorLens(lens).paused());
        console.log("Current Round:  ", MaseerAggregatorLens(lens).currentRound());
        console.log();
        console.log("NOTE: To change oracle name, deploy new implementation");
        console.log();
    }

    function _stringToBytes32(string memory s) internal pure returns (bytes32) {
        return bytes32(bytes(s));
    }

    function getLensAddress() external view returns (address) {
        return lensAddress;
    }
}
