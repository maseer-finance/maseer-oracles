// SPDX-License-Identifier: BUSL-1.1
pragma solidity ^0.8.28;

contract MockMaseerPrice {

    uint256 internal _price;
    uint8   internal _decimals;
    string  internal _name;
    mapping(address => uint256) internal _wards;
    mapping(address => uint256) internal _buds;

    constructor() {
        _wards[msg.sender] = 1;
        _buds[msg.sender] = 1;
    }

    function setPrice(uint256 price_) external {
        _price = price_;
    }

    function setDecimals(uint8 decimals_) external {
        _decimals = decimals_;
    }

    function setName(string memory name_) external {
        _name = name_;
    }

    function decimals() external view returns ( uint8 ) {
        return _decimals;
    }

    function read() external view returns (uint256) {
        return _price;
    }

    function paused() external view returns (bool) {
        return _price == 0;
    }

    function wards(address usr) external view returns (uint256) {
        return _wards[usr];
    }

    function bud(address usr) external view returns (uint256) {
        return _buds[usr];
    }

    function rely(address usr) external {
        _wards[usr] = 1;
    }

    function deny(address usr) external {
        _wards[usr] = 0;
    }

    function kiss(address usr) external {
        _buds[usr] = 1;
    }

    function diss(address usr) external {
        _buds[usr] = 0;
    }
    
}
