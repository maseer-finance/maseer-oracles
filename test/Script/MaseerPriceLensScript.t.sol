// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.13;

import {Test, console2} from "forge-std/Test.sol";
import {MaseerPriceLensScript} from "../../script/MaseerPriceLens.s.sol";
import {MockMaseerPrice} from "../mocks/MockMaseerPrice.sol";
import {MaseerPriceLens, MaseerImplementation} from "../../src/MaseerPriceLens.sol";
import {MaseerProxy} from "maseer-one/MaseerProxy.sol";

contract MaseerPriceLensScriptTest is Test {
    address public pip;
    MaseerPriceLensScript public script;

    function setUp() public {
        pip = address(new MockMaseerPrice());
        MockMaseerPrice(pip).setDecimals(6);
        MockMaseerPrice(pip).setPrice(1000000);
        MockMaseerPrice(pip).setName("TEST/USD");
        
        script = new MaseerPriceLensScript();
        MockMaseerPrice(pip).rely(tx.origin);
    }

    function _valid_USDC_lens(address _lens) internal view {
        MaseerPriceLens lens = MaseerPriceLens(_lens);
        assertEq(lens.name(), "USDT/USDC");
        assertEq(lens.decimals(), 6);
        assertEq(lens.pip(), pip);
    }

    function _valid_USDS_lens(address _lens) internal view {
        MaseerPriceLens lens = MaseerPriceLens(_lens);
        assertEq(lens.name(), "USDT/USDS");
        assertEq(lens.decimals(), 18);
        assertEq(lens.pip(), pip);
    }
    
    function _valid_USDe_lens(address _lens) internal view {
        MaseerPriceLens lens = MaseerPriceLens(_lens);
        assertEq(lens.name(), "USDT/USDe");
        assertEq(lens.decimals(), 18);
        assertEq(lens.pip(), pip);
    }
    
    function _valid_DAI_lens(address _lens) internal view {
        MaseerPriceLens lens = MaseerPriceLens(_lens);
        assertEq(lens.name(), "USDT/DAI");
        assertEq(lens.decimals(), 18);
        assertEq(lens.pip(), pip);
    }
    
    function _valid_USD1_lens(address _lens) internal view {
        MaseerPriceLens lens = MaseerPriceLens(_lens);
        assertEq(lens.name(), "USDT/USD1");
        assertEq(lens.decimals(), 18);
        assertEq(lens.pip(), pip);
    }
    
    function _valid_USDtb_lens(address _lens) internal view {
        MaseerPriceLens lens = MaseerPriceLens(_lens);
        assertEq(lens.name(), "USDT/USDtb");
        assertEq(lens.decimals(), 18);
        assertEq(lens.pip(), pip);
    }
    
    function _valid_FDUSD_lens(address _lens) internal view {
        MaseerPriceLens lens = MaseerPriceLens(_lens);
        assertEq(lens.name(), "USDT/FDUSD");
        assertEq(lens.decimals(), 18);
        assertEq(lens.pip(), pip);
    }
    
    function _valid_PYUSD_lens(address _lens) internal view {
        MaseerPriceLens lens = MaseerPriceLens(_lens);
        assertEq(lens.name(), "USDT/PYUSD");
        assertEq(lens.decimals(), 6);
        assertEq(lens.pip(), pip);
    }

    function _correct_auth(address _lens) internal view {
        assertTrue(MaseerProxy(_lens).wardsProxy(script.AUTH()) == 1);
        assertTrue(MaseerProxy(_lens).wardsProxy(script.DEPLOYER()) == 0);
        assertTrue(MaseerPriceLens(_lens).wards(script.DEPLOYER()) == 0);
    }

    function test_script_run_all() public {
        script.setUp(pip);
        script.run_all();

        _valid_USDC_lens(script.lens_addresses(0));
        _correct_auth(script.lens_addresses(0));

        _valid_USDS_lens(script.lens_addresses(1));
        _correct_auth(script.lens_addresses(1));

        _valid_USDe_lens(script.lens_addresses(2));
        _correct_auth(script.lens_addresses(2));

        _valid_DAI_lens(script.lens_addresses(3));
        _correct_auth(script.lens_addresses(3));

        _valid_USD1_lens(script.lens_addresses(4));
        _correct_auth(script.lens_addresses(4));

        _valid_USDtb_lens(script.lens_addresses(5));
        _correct_auth(script.lens_addresses(5));

        _valid_FDUSD_lens(script.lens_addresses(6));
        _correct_auth(script.lens_addresses(6));

        _valid_PYUSD_lens(script.lens_addresses(7));
        _correct_auth(script.lens_addresses(7));
    }

    function test_script_run_USDC() public {
        
        script.setUp(pip);
        script.run(0);

        _valid_USDC_lens(script.lens_addresses(0));
        _correct_auth(script.lens_addresses(0));
    }

    function test_script_run_USDS() public {

        script.setUp(pip);
        script.run(1);

        _valid_USDS_lens(script.lens_addresses(1));
        _correct_auth(script.lens_addresses(1));
    }

    function test_script_run_USDe() public {

        script.setUp(pip);
        script.run(2);

        _valid_USDe_lens(script.lens_addresses(2));
        _correct_auth(script.lens_addresses(2));
    }

    function test_script_run_DAI() public {

        script.setUp(pip);
        script.run(3);

        _valid_DAI_lens(script.lens_addresses(3));
        _correct_auth(script.lens_addresses(3));
    }

    function test_script_run_USD1() public {

        script.setUp(pip);
        script.run(4);

        _valid_USD1_lens(script.lens_addresses(4));
        _correct_auth(script.lens_addresses(4));

    }

    function test_script_run_USDtb() public {

        script.setUp(pip);
        script.run(5);

        _valid_USDtb_lens(script.lens_addresses(5));
        _correct_auth(script.lens_addresses(5));

    }

    function test_script_run_FDUSD() public {

        script.setUp(pip);
        script.run(6);

        _valid_FDUSD_lens(script.lens_addresses(6));
        _correct_auth(script.lens_addresses(6));

    }

    function test_script_run_PYUSD() public {

        script.setUp(pip);
        script.run(7);

        _valid_PYUSD_lens(script.lens_addresses(7));
        _correct_auth(script.lens_addresses(7));
    }
}