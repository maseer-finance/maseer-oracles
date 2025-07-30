// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.13;

import {Script, console} from "forge-std/Script.sol";
import {MaseerAggregatorLens} from "../src/MaseerAggregatorLens.sol";
import {MaseerProxy} from "maseer-one/MaseerProxy.sol";

contract MaseerAggregatorLensScript is Script {

    // Mainnet
    address public constant AUTH      = 0xb56F413dbCe352cfd71f221029CFC84580133F66;
    address public constant CLUSDTUSD = 0x3E7d1eAB13ad0104d2750B8863b489D65364e32D;

    address public pip;
    address public DEPLOYER;
    address public lensAddress;

    function setUp(address pip_) public {
        pip = pip_;
    }

    function run() public {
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

        // Deploy implementation
        address impl = address(new MaseerAggregatorLens(pip, CLUSDTUSD));
        console.log("Lens Impl  ", address(impl));

        // Deploy proxy
        address lens = address(new MaseerProxy(impl));
        console.log("Lens Proxy ", address(lens));

        // NOTE: Oracle name will be set later by multisig via:
        // MaseerAggregatorLens(lens).file("name", _stringToBytes32("CANA/USD@Maseer"));

        // Set up lens auth to AUTH
        MaseerAggregatorLens(lens).rely(AUTH);

        // Set up Proxy auth to AUTH
        MaseerProxy(lens).relyProxy(AUTH);
        // DEPLOYER should not have access to the proxy
        MaseerProxy(lens).denyProxy(DEPLOYER);
        // This implementation does not use traditional auth so we need to deny the deployer
        MaseerAggregatorLens(lens).deny(DEPLOYER);

        lensAddress = lens;

        console.log();
        console.log("********* Deployed MaseerAggregatorLens *********");
        console.log("Proxy Address:  ", lens);
        console.log("Implementation: ", impl);
        console.log("Oracle Name:    (empty - to be set by multisig)");
        console.log("Decimals:       8 (Chainlink standard)");
        console.log("Source:         CANA/USDT (6 decimals) * USDT/USD oracle -> CANA/USD (8 decimals)");
        console.log("USDT/USD:       Live price from Chainlink oracle");
        console.log();
        console.log("POST-DEPLOYMENT: Multisig should call:");
        console.log("lens.file(\"name\", \"CANA/USD@Maseer\")");
        console.log();
        console.log("For Gnosis Safe UI:");
        console.log("Method: file");
        console.log("what (bytes32):  0x6e616d6500000000000000000000000000000000000000000000000000000000");
        console.log("data (bytes32):  0x43414e412f555344404d6173656572000000000000000000000000000000000000");
        console.log("(Convert strings to bytes32 using: cast --to-bytes32 \"string\")");
        console.log();
    }

    function _stringToBytes32(string memory s) internal pure returns (bytes32) {
        return bytes32(bytes(s));
    }

    function getLensAddress() external view returns (address) {
        return lensAddress;
    }
}
