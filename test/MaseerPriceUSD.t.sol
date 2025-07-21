// SPDX-License-Identifier: BUSL-1.1
pragma solidity ^0.8.28;

import {Test, console2} from "forge-std/Test.sol";

import {MaseerPriceUSD, MaseerImplementation} from "../src/MaseerPriceUSD.sol";
import {MockMaseerPrice} from "./mocks/MockMaseerPrice.sol";
import {MaseerProxy} from "maseer-one/MaseerProxy.sol";

contract MaseerOnePriceTest is Test {

    address        alice;
    address        bob;
    address        carol;
    address        david;
    address        pipAuth;
    address        pipBud;
    address        usdtPip;
    address        pipImpl;
    MaseerPriceUSD pip;

    constructor () {
        alice  = makeAddr("alice");
        bob    = makeAddr("bob");
        carol  = makeAddr("carol");
        david  = makeAddr("david");
        
        pipAuth = makeAddr("pipAuth");
        pipBud  = makeAddr("pipBud");
        
        usdtPip = address(new MockMaseerPrice());
        pipImpl = address(new MaseerPriceUSD());
        pip = MaseerPriceUSD(address(new MaseerProxy(pipImpl)));
        pip.file("usdtpip", bytes32(uint256(uint160(usdtPip))));

        pip.rely(pipAuth);
        pip.kiss(pipBud);
    }

    function setUp() public {
        MockMaseerPrice(usdtPip).setDecimals(6);
        MockMaseerPrice(usdtPip).setPrice(1000000);
    }

    // MaseerPriceUSD Tests
    function test_scales_from_6_to_18_decimals() public {
        pip.file("decimals", bytes32(uint256(18)));
        pip.file("price", bytes32(uint256(1e18)));

        assertEq(pip.read(), 1e18);
    }

    function test_scales_from_6_to_6_decimals() public {
        pip.file("decimals", bytes32(uint256(6)));
        pip.file("price", bytes32(uint256(1e6)));

        assertEq(pip.read(), 1e6);
    }

    function test_scales_from_6_to_2_decimals() public {
        pip.file("decimals", bytes32(uint256(2)));
        pip.file("price", bytes32(uint256(1e2)));

        assertEq(pip.read(), 1e2);
    }

    function test_properly_converts_CANA_price_to_DAI() public {
        pip.file("decimals", bytes32(uint256(18)));
        pip.file("price", bytes32(uint256(1e18)));
        MockMaseerPrice(usdtPip).setPrice(27.34 * 1e6);

        assertEq(pip.read(), 27.34 * 1e18);
    }

    function test_properly_converts_CANA_price_to_USDC() public {
        pip.file("decimals", bytes32(uint256(6)));
        pip.file("price", bytes32(uint256(1e6)));
        MockMaseerPrice(usdtPip).setPrice(27.34 * 1e6);

        assertEq(pip.read(), 27.34 * 1e6);
    }

    function test_properly_converts_CANA_price_to_GUSD() public {
        pip.file("decimals", bytes32(uint256(2)));
        pip.file("price", bytes32(uint256(1e2)));
        MockMaseerPrice(usdtPip).setPrice(27.3456 * 1e6);

        assertEq(pip.read(), 27.34 * 1e2);
    }

    // MaseerPrice Tests
    function testPoke() public {
        assertEq(pip.read(), 0);

        vm.expectEmit();
        emit MaseerPriceUSD.Poke(30240000, block.timestamp);
        vm.prank(pipBud);
        pip.poke(30240000);

        assertEq(pip.read(), 30240000);

        // bob is not authorized to update the price
        vm.prank(bob);
        vm.expectRevert(abi.encodeWithSelector(MaseerImplementation.NotAuthorized.selector, bob));
        pip.poke(1337);
        assertEq(pip.read(), 30240000);
    }

    function testKiss() public {

        assertEq(pip.bud(alice), 0);
        assertEq(pip.bud(bob), 0);

        vm.prank(pipAuth);
        pip.kiss(alice);

        assertEq(pip.bud(alice), 1);
        assertEq(pip.bud(bob), 0);

        vm.prank(pipAuth);
        pip.kiss(bob);

        assertEq(pip.bud(alice), 1);
        assertEq(pip.bud(bob), 1);

        vm.expectRevert();
        vm.prank(bob);
        pip.kiss(carol);
    }

    function testDiss() public {

        vm.prank(pipAuth);
        pip.kiss(alice);
        vm.prank(pipAuth);
        pip.kiss(bob);

        assertEq(pip.bud(alice), 1);
        assertEq(pip.bud(bob), 1);

        vm.expectRevert();
        vm.prank(bob);
        pip.diss(alice);

        vm.prank(pipAuth);
        pip.diss(alice);

        assertEq(pip.bud(alice), 0);
        assertEq(pip.bud(bob), 1);

        vm.prank(pipAuth);
        pip.diss(bob);

        assertEq(pip.bud(alice), 0);
        assertEq(pip.bud(bob), 0);
    }

    function testPause() public {
        assertTrue(pip.paused());

        vm.prank(pipBud);
        pip.poke(1);

        // Not paused if price is anything other than 0
        assertTrue(!pip.paused());

        vm.prank(pipAuth);
        pip.pause();

        assertTrue(pip.paused());
        assertEq(pip.read(), 0);
    }

    function testPause_Underlying() public {
        assertTrue(pip.paused());
        assertFalse(MockMaseerPrice(usdtPip).paused());

        vm.prank(pipBud);
        pip.poke(1);

        // Not paused if price is anything other than 0
        assertFalse(pip.paused());
        assertFalse(MockMaseerPrice(usdtPip).paused());

        MockMaseerPrice(usdtPip).setPrice(0);

        assertTrue(pip.paused());
        assertEq(pip.read(), 0);
    }

    function testPriceName() public {
        assertEq(pip.name(), "");

        vm.prank(pipAuth);
        pip.file("name", "CANAUSDT");

        assertEq(pip.name(), "CANAUSDT");

        vm.prank(bob);
        vm.expectRevert(abi.encodeWithSelector(MaseerImplementation.NotAuthorized.selector, bob));
        pip.file("name", "URHACKED");

        assertEq(pip.name(), "CANAUSDT");
    }

    function testPriceRead() public {
        assertEq(pip.read(), 0);

        // Example where price is $30.24
        // 1 CANA = 30.24 USDT
        // 30.24 * 10^6 = 30_240000
        vm.prank(pipBud);
        pip.poke(30240000);

        assertEq(pip.read(), 30240000);

        // bob is not authorized to update the price
        vm.prank(bob);
        vm.expectRevert(abi.encodeWithSelector(MaseerImplementation.NotAuthorized.selector, bob));
        pip.poke(1337);
        assertEq(pip.read(), 30240000);

        // update price via file
        vm.prank(pipAuth);
        pip.file("price", bytes32(uint256(30240001)));

        assertEq(pip.read(), 30240001);
    }

    function testFuzzPriceUpdate(uint256 _price, uint256 _rand) public {

        // Fail 10% of the time
        bool _nope = (_rand % 10 == 0);
        if (_nope) {
            vm.expectRevert(abi.encodeWithSelector(MaseerImplementation.NotAuthorized.selector, address(this)));
            pip.poke(_price);
            return;
        }

        vm.prank(pipBud);
        pip.poke(_price);

        assertEq(pip.read(), _price);

        vm.prank(pipBud);
        pip.poke(0);
        assertEq(pip.read(), 0);

        vm.prank(pipAuth);
        pip.file("price", bytes32(_price));

        assertEq(pip.read(), _price);
    }

    function testFuzzNameUpdate(bytes32 _name) public {

        vm.prank(pipAuth);
        pip.file("name", _name);

        assertEq(pip.name(), _bytes32toString(_name));
    }

    function testFuzzDecimalsUpdate(uint256 _decimals) public {

        _decimals = bound(_decimals, 0, 20);

        if (_decimals > 18) {
            vm.expectRevert(abi.encodeWithSelector(MaseerImplementation.UnrecognizedParam.selector, bytes32(_decimals)));
            vm.prank(pipAuth);
            pip.file("decimals", bytes32(_decimals));
            return;
        }

        vm.prank(pipAuth);
        pip.file("decimals", bytes32(_decimals));

        assertEq(pip.decimals(), _decimals);
    }

    function _bytes32toString(bytes32 _bytes32) internal pure returns (string memory) {
        uint256 length = 0;
        while (length < 32 && _bytes32[length] != 0) {
            length++;
        }

        bytes memory bytesArray = new bytes(length);
        for (uint256 i = 0; i < length; i++) {
            bytesArray[i] = _bytes32[i];
        }

        return string(bytesArray);
    }
}
