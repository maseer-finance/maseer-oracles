// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.13;

import {Test, console2} from "forge-std/Test.sol";
import {MaseerAggregatorLensScript} from "../../script/MaseerAggregatorLens.s.sol";
import {MockMaseerPrice} from "../mocks/MockMaseerPrice.sol";
import {ChainlinkAggregatorMock} from "../mocks/ChainlinkAggregatorMock.sol";
import {MaseerAggregatorLens, MaseerImplementation} from "../../src/MaseerAggregatorLens.sol";
import {MaseerProxy} from "maseer-one/MaseerProxy.sol";

contract MaseerAggregatorLensScriptTest is Test {
    address public pip;
    ChainlinkAggregatorMock public usdtUsdOracle;
    MaseerAggregatorLensScript public script;

    function setUp() public {
        pip = address(new MockMaseerPrice());
        MockMaseerPrice(pip).setDecimals(6);
        MockMaseerPrice(pip).setPrice(1000000); // 1.0 CANA per USDT
        MockMaseerPrice(pip).setName("CANA/USD@Maseer");

        usdtUsdOracle = new ChainlinkAggregatorMock(8);
        usdtUsdOracle.setAnswer(100000000); // 1.0 USD in 8 decimals

        // Deploy the mock oracle at the hardcoded address used by the script
        address hardcodedAddress = 0x3E7d1eAB13ad0104d2750B8863b489D65364e32D;
        vm.etch(hardcodedAddress, address(usdtUsdOracle).code);

        // Set the storage directly since constructor didn't run
        vm.store(hardcodedAddress, bytes32(uint256(1)), bytes32(uint256(8))); // Set _decimals to 8 at slot 1

        // Initialize the mock oracle at the hardcoded address
        ChainlinkAggregatorMock(hardcodedAddress).setAnswer(100000000);

        script = new MaseerAggregatorLensScript();
        MockMaseerPrice(pip).rely(tx.origin);
    }

    function _valid_CANAUSD_lens(address _lens) internal view {
        MaseerAggregatorLens lens = MaseerAggregatorLens(_lens);

        // Check basic configuration
        assertEq(lens.description(), "CANA/USD@Maseer");
        assertEq(lens.decimals(), 8);
        assertEq(lens.version(), 1);
        assertEq(lens.pip(), pip);

        // Check price conversion works
        int256 currentPrice = lens.currentAnswer();
        assertEq(currentPrice, 100000000); // 1.0 CANA in 8 decimals

        // Check oracle is not paused
        assertFalse(lens.paused());

        // Check latestRoundData works
        (uint80 roundId, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound) = lens.latestRoundData();
        assertEq(roundId, 0); // Uninitialized storage
        assertEq(answer, 100000000); // Live price
        assertEq(startedAt, block.timestamp);
        assertEq(updatedAt, block.timestamp);
        assertEq(answeredInRound, 0);
    }

    function _correct_access_control(address _lens) internal view {
        // Check proxy access control
        assertTrue(MaseerProxy(_lens).wardsProxy(script.AUTH()) == 1);
        assertTrue(MaseerProxy(_lens).wardsProxy(script.DEPLOYER()) == 0);

        // Check lens access control (delegates to pip)
        // Note: DEPLOYER has wards permission on the pip from test setup,
        // but doesn't have bud permission (which is what matters for poke)
        assertTrue(MaseerAggregatorLens(_lens).lensWards(script.DEPLOYER()) == 1); // Has wards on pip
        assertTrue(MaseerAggregatorLens(_lens).bud(script.DEPLOYER()) == 0);        // No bud permission
    }

    function _test_chainlink_compatibility(address _lens) internal view {
        MaseerAggregatorLens lens = MaseerAggregatorLens(_lens);

        // Test that it implements required Chainlink functions
        assertTrue(lens.decimals() == 8);
        assertTrue(lens.version() > 0);
        assertTrue(bytes(lens.description()).length > 0);

        // Test latestRoundData returns valid data
        (uint80 roundId, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound) = lens.latestRoundData();
        assertTrue(answer > 0);
        assertTrue(startedAt > 0);
        assertTrue(updatedAt > 0);
        assertEq(roundId, answeredInRound);

        // Test currentAnswer matches latestRoundData answer
        assertEq(lens.currentAnswer(), answer);
    }

    function test_script_deployment() public {
        script.setUp(pip);
        script.run();

        address lensAddress = script.getLensAddress();
        assertTrue(lensAddress != address(0));

        _valid_CANAUSD_lens(lensAddress);
        _correct_access_control(lensAddress);
        _test_chainlink_compatibility(lensAddress);
    }

    function test_deployed_lens_price_conversion() public {
        script.setUp(pip);
        script.run();

        address lensAddress = script.getLensAddress();
        MaseerAggregatorLens lens = MaseerAggregatorLens(lensAddress);

        // Test various price conversions
        uint256[] memory testPrices = new uint256[](5);
        testPrices[0] = 750000;   // 0.75 GEM per USDT
        testPrices[1] = 1000000;  // 1.00 GEM per USDT
        testPrices[2] = 1350000;  // 1.35 GEM per USDT
        testPrices[3] = 1250000;  // 1.25 GEM per USDT
        testPrices[4] = 2000000;  // 2.00 GEM per USDT

        for (uint i = 0; i < testPrices.length; i++) {
            MockMaseerPrice(pip).setPrice(testPrices[i]);

            int256 expectedAnswer = int256(testPrices[i] * 100); // 6 to 8 decimal conversion
            assertEq(lens.currentAnswer(), expectedAnswer);

            (, int256 latestAnswer, , , ) = lens.latestRoundData();
            assertEq(latestAnswer, expectedAnswer);
        }
    }

    function test_deployed_lens_poke_functionality() public {
        script.setUp(pip);
        script.run();

        address lensAddress = script.getLensAddress();
        MaseerAggregatorLens lens = MaseerAggregatorLens(lensAddress);

        // Initial state
        assertEq(lens.currentRound(), 0);

        // Give pip bud permission to deployer for testing
        MockMaseerPrice(pip).kiss(address(this));

        // Test poke functionality
        lens.poke();
        assertEq(lens.currentRound(), 1);

        // Test stored vs live data after poke
        (uint80 storedRoundId, int256 storedAnswer, , , ) = lens.getRoundData(1);
        assertEq(storedRoundId, 1);
        assertEq(storedAnswer, 100000000);

        // Change price and verify live vs stored difference
        MockMaseerPrice(pip).setPrice(1500000);

        // Stored data should remain the same
        (, int256 stillStoredAnswer, , , ) = lens.getRoundData(1);
        assertEq(stillStoredAnswer, 100000000);

        // Live data should reflect new price
        assertEq(lens.currentAnswer(), 150000000);
        (, int256 liveAnswer, , , ) = lens.latestRoundData();
        assertEq(liveAnswer, 150000000);
    }

    function test_deployed_lens_error_conditions() public {
        script.setUp(pip);
        script.run();

        address lensAddress = script.getLensAddress();
        MaseerAggregatorLens lens = MaseerAggregatorLens(lensAddress);

        // Test oracle paused condition
        MockMaseerPrice(pip).setPrice(0);
        assertTrue(lens.paused());

        vm.expectRevert(MaseerAggregatorLens.OraclePaused.selector);
        lens.currentAnswer();

        vm.expectRevert(MaseerAggregatorLens.OraclePaused.selector);
        lens.latestRoundData();

        // Test invalid round access
        vm.expectRevert(MaseerAggregatorLens.InvalidRound.selector);
        lens.getRoundData(0);

        vm.expectRevert(MaseerAggregatorLens.InvalidRound.selector);
        lens.getRoundData(999);
    }

    function test_deployed_lens_access_control() public {
        script.setUp(pip);
        script.run();

        address lensAddress = script.getLensAddress();
        MaseerAggregatorLens lens = MaseerAggregatorLens(lensAddress);

        address unauthorized = makeAddr("unauthorized");

        // Test unauthorized poke
        vm.expectRevert(abi.encodeWithSelector(MaseerImplementation.NotAuthorized.selector, unauthorized));
        vm.prank(unauthorized);
        lens.poke();

        // Test unauthorized file
        vm.expectRevert(abi.encodeWithSelector(MaseerImplementation.NotAuthorized.selector, unauthorized));
        vm.prank(unauthorized);
        lens.file("name", bytes32("HACKED"));
    }

    function test_script_addresses_match() public {
        script.setUp(pip);
        script.run();

        address lensFromGetter = script.getLensAddress();
        address lensFromScript = script.lensAddress();

        assertEq(lensFromGetter, lensFromScript);
        assertTrue(lensFromGetter != address(0));
    }
}
