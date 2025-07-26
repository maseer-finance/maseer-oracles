// SPDX-License-Identifier: BUSL-1.1
pragma solidity ^0.8.28;

import {Test, console2} from "forge-std/Test.sol";

import {MaseerAggregatorLens, MaseerImplementation} from "../src/MaseerAggregatorLens.sol";
import {MockMaseerPrice} from "./mocks/MockMaseerPrice.sol";
import {MaseerProxy} from "maseer-one/MaseerProxy.sol";

contract MaseerAggregatorLensTest is Test {

    address             alice;
    address             bob;
    address             pipAuth;
    address             pipBud;
    address             usdtPip;
    address             pipImpl;
    MaseerAggregatorLens lens;

    constructor () {
        alice  = makeAddr("alice");
        bob    = makeAddr("bob");

        pipAuth = makeAddr("pipAuth");
        pipBud  = makeAddr("pipBud");

        usdtPip = address(new MockMaseerPrice());
        MockMaseerPrice(usdtPip).setDecimals(6); // Set decimals before creating lens
        MockMaseerPrice(usdtPip).rely(pipAuth);
        MockMaseerPrice(usdtPip).kiss(pipBud);

        pipImpl = address(new MaseerAggregatorLens(usdtPip));
        lens = MaseerAggregatorLens(address(new MaseerProxy(pipImpl)));
        lens.deny(address(this));
    }

    function setUp() public {
        MockMaseerPrice(usdtPip).setDecimals(6);
        MockMaseerPrice(usdtPip).setPrice(1000000); // 1.0 in 6 decimals
    }

    // Constructor Tests
    function test_constructor_sets_pip() public view {
        assertEq(lens.pip(), usdtPip);
    }

    function test_constructor_sets_decimals() public view {
        assertEq(lens.decimals(), 8);
    }

    function test_constructor_sets_version() public view {
        assertEq(lens.version(), 1);
    }

    function test_constructor_reverts_wrong_decimals() public {
        MockMaseerPrice(usdtPip).setDecimals(18);
        vm.expectRevert("MaseerAggregatorLens: pip must have 6 decimals");
        new MaseerAggregatorLens(usdtPip);
    }

    // currentAnswer Tests
    function test_currentAnswer_returns_scaled_price() public view {
        // 1.0 in 6 decimals (1000000) should become 100000000 in 8 decimals
        assertEq(lens.currentAnswer(), 100000000);
    }

    function test_currentAnswer_scales_different_values() public {
        MockMaseerPrice(usdtPip).setPrice(1500000); // 1.5 in 6 decimals
        assertEq(lens.currentAnswer(), 150000000); // 1.5 in 8 decimals

        MockMaseerPrice(usdtPip).setPrice(500000); // 0.5 in 6 decimals
        assertEq(lens.currentAnswer(), 50000000); // 0.5 in 8 decimals
    }

    function test_currentAnswer_reverts_when_paused() public {
        MockMaseerPrice(usdtPip).setPrice(0);
        vm.expectRevert(MaseerAggregatorLens.OraclePaused.selector);
        lens.currentAnswer();
    }

    // latestRoundData Tests
    function test_latestRoundData_returns_correct_data() public {
        // Need to initialize the proxy storage first
        vm.prank(pipBud);
        lens.poke();

        (
            uint80 roundId,
            int256 answer,
            uint256 startedAt,
            uint256 updatedAt,
            uint80 answeredInRound
        ) = lens.latestRoundData();

        assertEq(roundId, 1);
        assertEq(answer, 100000000); // 1.0 in 8 decimals
        assertEq(answeredInRound, 1);
    }

    function test_latestRoundData_reverts_when_paused() public {
        MockMaseerPrice(usdtPip).setPrice(0);
        vm.expectRevert(MaseerAggregatorLens.OraclePaused.selector);
        lens.latestRoundData();
    }

    function test_latestRoundData_uses_poke_timestamp() public {
        vm.prank(pipBud);
        lens.poke();

        uint256 pokeTime = block.timestamp;

        vm.warp(block.timestamp + 100);

        (, , uint256 startedAt, uint256 updatedAt, ) = lens.latestRoundData();
        assertEq(startedAt, pokeTime);
        assertEq(updatedAt, pokeTime);
    }

    // poke Tests
    function test_poke_updates_round_and_timestamp() public {
        // Initialize first
        vm.prank(pipBud);
        lens.poke();

        uint80 initialRound = lens.currentRound();

        vm.prank(pipBud);
        lens.poke();

        assertEq(lens.currentRound(), initialRound + 1);
    }

    function test_poke_emits_event() public {
        vm.expectEmit(true, true, true, true);
        emit MaseerAggregatorLens.Poke(100000000, block.timestamp, 1);

        vm.prank(pipBud);
        lens.poke();
    }

    function test_poke_reverts_unauthorized() public {
        vm.expectRevert(abi.encodeWithSelector(MaseerImplementation.NotAuthorized.selector, alice));
        vm.prank(alice);
        lens.poke();
    }

    function test_poke_reverts_when_pip_zero() public {
        MockMaseerPrice(usdtPip).setPrice(0);
        vm.expectRevert("MaseerAggregatorLens: invalid pip value");
        vm.prank(pipBud);
        lens.poke();
    }

    // getRoundData Tests
    function test_getRoundData_current_round() public {
        // Initialize storage first
        vm.prank(pipBud);
        lens.poke();

        (
            uint80 roundId,
            int256 answer,
            ,
            ,
            uint80 answeredInRound
        ) = lens.getRoundData(1);

        assertEq(roundId, 1);
        assertEq(answer, 100000000);
        assertEq(answeredInRound, 1);
    }

    function test_getRoundData_after_poke() public {
        // First poke to initialize
        vm.prank(pipBud);
        lens.poke();

        // Second poke to increment round
        vm.prank(pipBud);
        lens.poke();

        (
            uint80 roundId,
            int256 answer,
            ,
            ,
            uint80 answeredInRound
        ) = lens.getRoundData(2);

        assertEq(roundId, 2);
        assertEq(answer, 100000000);
        assertEq(answeredInRound, 2);
    }

    function test_getRoundData_reverts_invalid_round() public {
        vm.expectRevert("MaseerAggregatorLens: invalid round");
        lens.getRoundData(0);

        vm.expectRevert("MaseerAggregatorLens: invalid round");
        lens.getRoundData(999);
    }

    // file Tests
    function test_file_sets_name() public {
        vm.prank(pipAuth);
        lens.file("name", bytes32("TEST_ORACLE"));

        assertEq(lens.description(), "TEST_ORACLE");
    }

    function test_file_reverts_unauthorized() public {
        vm.expectRevert(abi.encodeWithSelector(MaseerImplementation.NotAuthorized.selector, alice));
        vm.prank(alice);
        lens.file("name", bytes32("TEST"));
    }

    function test_file_reverts_unrecognized_param() public {
        vm.expectRevert(abi.encodeWithSelector(MaseerImplementation.UnrecognizedParam.selector, bytes32("invalid")));
        vm.prank(pipAuth);
        lens.file("invalid", bytes32("invalid"));
    }

    // Access Control Tests
    function test_lensWards() public {
        assertEq(lens.lensWards(pipAuth), 1);
        assertEq(lens.lensWards(alice), 0);
    }

    function test_bud() public {
        assertEq(lens.bud(pipBud), 1);
        assertEq(lens.bud(alice), 0);
    }

    // Utility Tests
    function test_paused() public {
        assertEq(lens.paused(), false);

        MockMaseerPrice(usdtPip).setPrice(0);
        assertEq(lens.paused(), true);
    }

    function test_description_default() public {
        assertEq(lens.description(), "");
    }
}
