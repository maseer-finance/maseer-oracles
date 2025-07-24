// SPDX-License-Identifier: BUSL-1.1
pragma solidity ^0.8.28;

import {Test, console2} from "forge-std/Test.sol";
import {MaseerPriceLensProxy} from "../src/MaseerPriceLensProxy.sol";
import {MaseerPriceLensImpl} from "../src/MaseerPriceLensImpl.sol";
import {MockMaseerPrice} from "./mocks/MockMaseerPrice.sol";

contract MaseerPriceLensProxyTest is Test {

    address              alice;
    address              bob;
    address              carol;
    MaseerPriceLensImpl  _testLens;
    MaseerPriceLensProxy _testProxy;
    address              usdtPip;


    constructor () {
        alice  = makeAddr("alice");
        bob    = makeAddr("bob");
        carol  = makeAddr("carol");
        usdtPip = address(new MockMaseerPrice());
    }

    function setUp() public {
        MockMaseerPrice(usdtPip).setDecimals(6);
        MockMaseerPrice(usdtPip).setPrice(1000000);
        _testLens  = new MaseerPriceLensImpl(usdtPip, 18);
        _testProxy = new MaseerPriceLensProxy(address(_testLens));
    }

    function testProxyAuth() public view {
        assertEq(_testProxy.impl(), address(_testLens));
        assertEq(_testProxy.wardsProxy(address(this)), 1);
        assertEq(_testProxy.wardsProxy(address(_testLens)), 0);
        assertEq(_testProxy.wardsProxy(address(_testProxy)), 0);
        assertEq(_testProxy.wardsProxy(address(0)), 0);
    }

    function testProxyRely() public {
        assertEq(_testProxy.impl(), address(_testLens));
        assertEq(_testProxy.wardsProxy(address(this)), 1);

        // Deployer can rely new auth
        _testProxy.relyProxy(alice);

        assertEq(_testProxy.wardsProxy(alice), 1);
        assertEq(_testProxy.wardsProxy(address(this)), 1);

        // Auth can rely others
        vm.prank(alice);
        _testProxy.relyProxy(bob);

        assertEq(_testProxy.wardsProxy(bob), 1);
        assertEq(_testProxy.wardsProxy(alice), 1);
        assertEq(_testProxy.wardsProxy(address(this)), 1);

        // alice is not authorized to rely
        vm.expectRevert(MaseerPriceLensProxy.NotAuthorized.selector);
        vm.prank(carol);
        _testProxy.relyProxy(alice);
    }

    function testProxyDeny() public {
        _testProxy.relyProxy(alice);
        _testProxy.relyProxy(bob);
        _testProxy.relyProxy(carol);
        assertEq(_testProxy.wardsProxy(alice), 1);
        assertEq(_testProxy.wardsProxy(bob), 1);
        assertEq(_testProxy.wardsProxy(carol), 1);
        assertEq(_testProxy.wardsProxy(address(this)), 1);

        // Auth can deny deployer
        vm.prank(alice);
        _testProxy.denyProxy(address(this));

        assertEq(_testProxy.wardsProxy(alice), 1);
        assertEq(_testProxy.wardsProxy(bob), 1);
        assertEq(_testProxy.wardsProxy(carol), 1);
        assertEq(_testProxy.wardsProxy(address(this)), 0);

        // Auth can deny themselves
        vm.prank(bob);
        _testProxy.denyProxy(bob);

        assertEq(_testProxy.wardsProxy(alice), 1);
        assertEq(_testProxy.wardsProxy(bob), 0);
        assertEq(_testProxy.wardsProxy(carol), 1);
        assertEq(_testProxy.wardsProxy(address(this)), 0);

        // Auth can deny others
        vm.prank(carol);
        _testProxy.denyProxy(alice);

        assertEq(_testProxy.wardsProxy(alice), 0);
        assertEq(_testProxy.wardsProxy(bob), 0);
        assertEq(_testProxy.wardsProxy(carol), 1);
        assertEq(_testProxy.wardsProxy(address(this)), 0);

        // alice is no longer authorized to deny
        vm.expectRevert(MaseerPriceLensProxy.NotAuthorized.selector);
        vm.prank(alice);
        _testProxy.denyProxy(carol);

        assertEq(_testProxy.wardsProxy(alice), 0);
        assertEq(_testProxy.wardsProxy(bob), 0);
        assertEq(_testProxy.wardsProxy(carol), 1);
        assertEq(_testProxy.wardsProxy(address(this)), 0);
    }

    function testSwapImplementation() public {
        MaseerPriceLensImpl _newLens = new MaseerPriceLensImpl(usdtPip, 6);

        assertEq(_testProxy.impl(), address(_testLens));

        _testProxy.file(address(_newLens));
        assertEq(_testProxy.impl(), address(_newLens));
    }
}
